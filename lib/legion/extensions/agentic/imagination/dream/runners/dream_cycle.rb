# frozen_string_literal: true

require 'legion/logging'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/dream/helpers/agenda'
require 'legion/extensions/agentic/imagination/dream/helpers/association_walker'
require 'legion/extensions/agentic/imagination/dream/helpers/compaction'
require 'legion/extensions/agentic/imagination/dream/helpers/contradiction_detector'
require 'legion/extensions/agentic/imagination/dream/helpers/evidence'
require 'legion/extensions/agentic/imagination/dream/helpers/dream_journal'
require 'legion/extensions/agentic/imagination/dream/helpers/dream_store'
require 'legion/extensions/agentic/imagination/dream/helpers/llm_enhancer'
require 'legion/extensions/agentic/imagination/dream/helpers/workflow_forecast'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Runners
            module DreamCycle
              include Legion::Logging::Helper
              extend self

              def execute_dream_cycle(identity_observations: nil, **metadata)
                tracked = tracked?(task_id: metadata[:task_id])
                data = {}
                data[:identity_observations] = identity_observations if identity_observations.is_a?(Hash) && identity_observations.any?
                result = run_cycle(data: data, tracked: tracked)
                return result unless tracked

                if result[:reason] == :shutting_down || result.dig(:phases, :compaction, :reason) == :shutting_down
                  return result.merge(success: false, status: 'task.cancelled', reason: :shutting_down)
                end

                reason = skipped_reason(result: result, data: data)
                return result unless reason

                log.debug { "action=execute_dream_cycle status=task.skipped reason=#{reason}" }
                result.merge(success: false, status: 'task.skipped', reason: reason)
              end

              def run_cycle(data:, tracked:, **)
                return shutdown_result(phases: {}) if Legion::Settings[:client][:shutting_down]

                admitted = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamStore.admit!(owner: self)
                unless admitted
                  log.debug { 'action=execute_dream_cycle status=deferred reason=cycle_active' }
                  return { success: false, status: :deferred, reason: :cycle_active }
                end

                started = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC, :millisecond)

                client = memory
                store = memory_window(client: client)
                return unavailable_memory(client: client, tracked: tracked) unless store

                if store.is_a?(Legion::Extensions::Agentic::Memory::Trace::Helpers::Store) && store.identity
                  discard_pending_flush!
                  log.debug { 'action=execute_dream_cycle status=skipped reason=personal_store' }
                  return { success: false, status: :skipped, reason: :personal_store }
                end
                if @pending_flush
                  log.info { "action=retry_pending_flush traces=#{@pending_flush[:ids].size}" }
                  return retry_pending_flush(store: store)
                end

                # A cache store may have been populated by another runner.
                store.reload if store.is_a?(Legion::Extensions::Agentic::Memory::Trace::Helpers::CacheStore)
                prior = dream_store
                prior.expire_stale!
                draft = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamStore.new
                draft.agenda.concat(prior.agenda)
                run_phases(store: store, data: data, dreams: draft, pending: prior)
              rescue StandardError => e
                # Memory 0.2.8 reports an erased or superseded source separately
                # from ordinary storage failures. Only that window is retired.
                unless defined?(Legion::Extensions::Agentic::Memory::Trace::Helpers::LocalPersistence::StaleWindow) &&
                       e.is_a?(Legion::Extensions::Agentic::Memory::Trace::Helpers::LocalPersistence::StaleWindow)
                  raise
                end

                discard_pending_flush!
                raise unless tracked

                handle_exception(e, level: :warn, operation: :dream_window)
                { success: false, status: :skipped, reason: :stale_window }
              ensure
                Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamStore.release!(owner: self) if admitted
                log.debug { "action=execute_dream_cycle elapsed_ms=#{::Process.clock_gettime(::Process::CLOCK_MONOTONIC, :millisecond) - started}" } if started
              end

              def run_phases(store:, data:, dreams:, pending:, **)
                results = {}
                committed = false
                interrupted = true
                log.info('[dream] cycle starting')
                begin
                  Legion::Extensions::Agentic::Imagination::Dream::Helpers::Constants::DREAM_CYCLE_PHASES.each do |phase|
                    break if Legion::Settings[:client][:shutting_down]

                    started = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC, :millisecond)
                    log.debug { "action=dream_phase phase=#{phase} status=started" }
                    results[phase] = public_send(:"phase_#{phase}", store: store, data: data, dreams: dreams, pending: pending)
                    if results[phase].key?(:error)
                      log.warn { "action=dream_phase phase=#{phase} status=failed" }
                      return { success: false, status: :failed, phase: phase, phases: results }
                    end

                    committed = true if phase == :consolidation_commit
                    log.debug do
                      "action=dream_phase phase=#{phase} status=#{results[phase].fetch(:status, :completed)} " \
                        "elapsed_ms=#{::Process.clock_gettime(::Process::CLOCK_MONOTONIC, :millisecond) - started}"
                    end
                    break if Legion::Settings[:client][:shutting_down]

                    if phase == :memory_audit && select_review!(data: data, dreams: dreams) == :compact
                      store.flush
                      return compact_history(store: store, results: results, scope: data[:journal_scope])
                    end
                    next unless phase == :agenda_formation

                    reflection = prepare_journal(results: results, data: data, dreams: dreams)
                    data[:journal_narrative] = reflection[:narrative]
                    break if Legion::Settings[:client][:shutting_down]
                    next unless reflection[:status] == :deferred

                    log.warn { "action=prepare_journal status=deferred reason=#{reflection.fetch(:reason, :agenda_deferred)}" }
                    store.flush unless data[:windowed]
                    return reflection.merge(success: false, phases: results)
                  end
                  interrupted = false
                ensure
                  # Once Memory has accepted the batch, record its signatures even if
                  # shutdown or a later phase interrupts us. Explicit nil skips inference.
                  checkpoint_journal!(results: results, phase_data: data, interrupted: interrupted) if committed
                end
                return shutdown_result(phases: results, store: store, windowed: data[:windowed]) if Legion::Settings[:client][:shutting_down]

                log.info("[dream] cycle complete: #{results.keys.join(', ')}")
                { success: true, status: :completed, phases: results }
              end

              private :run_cycle, :run_phases

              def phase_memory_audit(store: memory.store, data: phase_data, **)
                dream = Legion::Extensions::Agentic::Imagination.settings[:dream]
                initial_strength = Legion::Extensions::Agentic::Memory.settings[:trace][:starting_strengths][:episodic]
                # Memory's Decay and TierMigration actors own maintenance.
                traces = store.all_traces
                log.debug { "action=memory_audit traces=#{traces.size} categories=#{traces.map { |trace| trace[:trace_type] }.tally}" }
                candidates = traces.select do |t|
                  t[:trace_type] == :episodic &&
                    t[:reinforcement_count] >= dream[:consolidation_candidate_threshold] &&
                    t[:strength] < initial_strength
                end
                candidates.each do |t|
                  next if t[:consolidation_candidate]

                  store.write_trace(trace: t.merge(consolidation_candidate: true))
                end

                unresolved = traces.select { |trace| unresolved_trace?(trace: trace, thresholds: dream[:unresolved]) }
                select_context!(store: store, data: data, traces: traces, unresolved: unresolved)

                log.debug { "[dream] memory_audit: maintenance=background candidates=#{candidates.size} unresolved=#{unresolved.size}" }
                {
                  maintenance:              :background,
                  decayed:                  0,
                  pruned:                   0,
                  migrated:                 0,
                  consolidation_candidates: candidates.size,
                  unresolved_count:         unresolved.size
                }
              end

              def phase_association_walk(store: memory.store, data: nil, dreams: dream_store, **)
                # An empty audit is authoritative. A direct phase call without
                # an audit batch retains the standalone unresolved-trace lookup.
                if data.nil?
                  data = phase_data
                  evidence = data[:evidence] if data[:evidence]&.any?
                else
                  evidence = data[:evidence]
                end
                start_trace = Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker.select_start_trace(
                  store: store, evidence: evidence
                )

                unless start_trace
                  log.debug { 'action=association_walk status=skipped reason=no_start_trace' }
                  data[:walk_results] = []
                  return { walk_results: [], start_trace: nil }
                end

                known   = Set.new(dreams.walk_results.map { |w| w[:path].join('->') })
                results = Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker.walk(
                  store: store, start_id: start_trace[:trace_id], known_paths: known
                )

                results.each do |wr|
                  dreams.record_walk_result(
                    source_id: start_trace[:trace_id], path: wr[:path], novelty_score: wr[:novelty_score]
                  )
                  wr[:path].each_cons(2) do |a_id, b_id|
                    memory.hebbian_link(trace_id_a: a_id, trace_id_b: b_id, store: store)
                  end
                end

                data[:walk_results] = results
                data[:source_ids] |= results.flat_map { |result| result[:path] } if data[:source_ids]
                log.debug { "[dream] association_walk: start=#{start_trace[:trace_id][0..7]} results=#{results.size}" }
                { walk_results: results, start_trace: start_trace[:trace_id] }
              end

              def phase_contradiction_resolution(store: memory.store, data: phase_data, dreams: dream_store, **)
                detected = Legion::Extensions::Agentic::Imagination::Dream::Helpers::ContradictionDetector.detect(
                  store: store, reviewed: data[:reviewed_signatures]
                )
                use_llm = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?
                strategy = Legion::Extensions::Agentic::Imagination.settings[:dream][:contradiction_resolution_strategy]

                resolutions = []
                detected.each do |contradiction|
                  ids = contradiction[:trace_ids]
                  if use_llm
                    verdict = contradiction_verdict(trace_ids: ids, store: store, strategy: strategy)
                    # A late reply must not change trust or start another request during shutdown.
                    break unless Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?
                  end

                  result = Legion::Extensions::Agentic::Imagination::Dream::Helpers::ContradictionDetector.resolve(
                    trace_ids: ids, store: store, strategy: strategy, verdict: verdict
                  )

                  dreams.record_contradiction(
                    trace_ids:  contradiction[:trace_ids],
                    domain:     contradiction[:domain],
                    resolution: result[:resolution]
                  )
                  data[:signatures] << contradiction[:signature] if data[:signatures]
                  data[:source_ids] |= ids if data[:source_ids]
                  resolutions << result.merge(
                    domain:    contradiction[:domain],
                    valence_a: contradiction[:valence_a],
                    valence_b: contradiction[:valence_b]
                  )
                end

                data[:contradictions] = resolutions
                resolved_count = resolutions.count { |r| r[:resolution] == :resolved }
                log.debug do
                  "[dream] contradiction_resolution: detected=#{detected.size} " \
                    "resolved=#{resolved_count} llm=#{use_llm}"
                end
                { detected: detected.size, resolutions: resolutions }
              end

              def phase_identity_entropy_check(data: phase_data, dreams: dream_store, observations: nil, **)
                data.delete(:entropy)
                measurements = observations || data.delete(:identity_observations)
                return unmeasured_identity(reason: :no_observations) unless measurements.is_a?(Hash) && measurements.any?
                return unmeasured_identity(reason: :identity_not_available) unless identity

                # Use only explicit measurements against observed dimensions.
                # Public traces, prior dreams and technical outcomes cannot supply them.
                model = identity.identity_status.fetch(:model)
                current = measurements.slice(*model.keys).select do |_, value|
                  value.is_a?(Numeric) && value.real? && value.finite? && value.between?(0, 1)
                end
                return unmeasured_identity(reason: :no_observations) if current.empty?

                current.select! { |name, _| model.fetch(name).fetch(:observations).positive? }
                return unmeasured_identity(reason: :no_baseline) if current.empty?

                result = identity.check_entropy(observations: current)
                return result if result[:meaningful] == false

                dreams.record_entropy(
                  entropy:        result[:entropy],
                  classification: result[:classification],
                  trend:          result[:trend]
                )
                data[:entropy] = result
                log.debug do
                  "action=identity_entropy status=completed dimensions=#{current.size} classification=#{result[:classification]} trend=#{result[:trend]}"
                end
                result
              end

              def phase_agenda_formation(data: phase_data, dreams: dream_store, pending: dreams, **)
                dreams.expire_stale!
                queued = dreams.agenda.size
                if pending.pending_writes? || (data[:compact] && queued.positive?)
                  log.debug { "action=agenda_formation status=reused agenda_items=#{queued} pending_writes=#{pending.pending_writes?}" }
                  return { agenda_items: queued }
                end

                config = Legion::Extensions::Agentic::Imagination.settings[:dream]
                capacity = config[:agenda_max_items]
                remaining = capacity - queued
                unless remaining.positive?
                  log.debug { "action=agenda_formation status=skipped reason=full capacity=#{capacity}" }
                  return { agenda_items: queued }
                end

                gaps = data.fetch(:growth_items) { review_growth!(limit: remaining, data: data, queued: dreams.agenda) }
                slots = proposal_capacity(data: data, gaps: gaps, remaining: remaining, reserve: config[:growth_reserve])
                retained = dreams.agenda + gaps.first(remaining - slots)
                items, synthesized = propose_checks(data: data, retained: retained, limit: slots)

                if items == :deferred || Legion::Settings[:client][:shutting_down]
                  log.debug { 'action=agenda_formation status=deferred' }
                  return { status: :deferred, agenda_items: queued }
                end

                items = items.first(slots)
                # A combined reply has already seen only the reserved checks.
                # A separate journal can still review unused agenda positions.
                gaps = gaps.first(remaining - (data[:combined_narrative] ? slots : items.size))
                gaps.each do |item|
                  data[:signatures]&.concat(
                    Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.growth_receipts(content: item.fetch(:content), recording: true)
                  )
                end
                (items + gaps).each do |item|
                  dreams.add_agenda_item(type: item[:type], content: item[:content], weight: item[:weight])
                end
                count = dreams.agenda.size
                log.info do
                  "action=agenda_formation status=prepared agenda_items=#{count} model=#{synthesized} " \
                    "architectural_gaps=#{gaps.size}"
                end
                { agenda_items: count }
              end

              def phase_consolidation_commit(store: memory.store, data: phase_data, dreams: dream_store, pending: dreams, **)
                snapshot = dreams.agenda.dup
                data[:agenda_snapshot] = snapshot
                traces = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Agenda.to_semantic_traces(
                  agenda_items: snapshot, partition_id: store.partition_id, journal_scope: data[:journal_scope]
                )
                staged = snapshot.zip(traces).map do |item, trace|
                  pending.stage_trace!(item: item, trace: trace)
                end
                accepted = staged.take_while { |trace| store.write_trace(trace: trace) }
                if data[:windowed] && accepted.size < snapshot.size
                  log.warn { "action=consolidation_commit status=uncommitted staged=#{snapshot.size} accepted=#{accepted.size}" }
                  return { traces_written: 0, dream_store_cleared: false, error: :trace_write_failed }
                end

                # SQLite and cache writes can fail at flush. An in-memory or
                # write-through store may return false or nil on a normal flush.
                if !pending.equal?(dreams) && accepted.any? && accepted.size == snapshot.size &&
                   store.is_a?(Legion::Extensions::Agentic::Memory::Trace::Helpers::Store)
                  remember_pending_flush!(store: store, data: data, traces: accepted)
                end
                if data[:windowed]
                  store.flush(source_ids: data.fetch(:source_ids), before_trace_id: data[:before_trace_id])
                else
                  store.flush
                end
                pending.acknowledge!(items: snapshot.first(accepted.size))
                if accepted.size < snapshot.size
                  log.warn { "action=consolidation_commit status=partial staged=#{snapshot.size} accepted=#{accepted.size}" }
                  return { traces_written: accepted.size, dream_store_cleared: false, error: :trace_write_failed }
                end

                # A proposed check cannot resolve its source observation.
                dreams.clear unless dreams.equal?(pending) && !dreams.agenda.empty?
                log.info("[dream] consolidation_commit: #{traces.size} traces written to memory")
                { traces_written: traces.size, dream_store_cleared: true }
              end

              def phase_knowledge_promotion(store: memory&.store, data: phase_data, **)
                return { status: :skipped, reason: :apollo_unavailable } unless defined?(Legion::Extensions::Apollo::Runners::Knowledge)

                promoted = promote_novel_associations(store: store, data: data) + promote_resolved_contradictions(data: data)
                log.debug { "[dream] knowledge_promotion: promoted=#{promoted}" }
                { promoted: promoted }
              end

              def phase_dream_reflection(data: phase_data, **)
                return { status: :skipped, reason: :extension_not_loaded } unless defined?(Legion::Extensions::Agentic::Self::Reflection::Client)

                client = Legion::Extensions::Agentic::Self::Reflection::Client.new
                evidence = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.review(data: data)
                result = client.reflect(tick_results: data, enhance: false)
                # Earlier optional Self clients ignore enhance and start another
                # model call. Use the explicit local selection API from 0.1.18.
                if evidence.any? && client.method(:reflect_on_dream).parameters.include?(%i[key enhance])
                  review = client.reflect_on_dream(dream_results: { evidence: evidence }, enhance: false)
                  if data[:workflow_reviews] && !selected_workflow_check?(review: review, evidence: evidence, chosen: data[:workflow_check])
                    log.debug { 'action=dream_reflection status=skipped reason=workflow_check_withheld' }
                    review = { status: :skipped, reason: :workflow_check_withheld }
                  end
                  data[:dream_reflection] = review
                  result = result.merge(review)
                end
                data[:dream_health] = result[:cognitive_health]
                log.debug do
                  "action=dream_reflection source=#{result[:source]} selected=#{result.dig(:proposal, :field)} " \
                    "evidence_fields=#{evidence.keys.join(',')} health=#{result[:cognitive_health]}"
                end
                result
              end

              def phase_dream_narration(data: phase_data, **)
                return { status: :skipped, reason: :journal_disabled } unless Legion::Extensions::Agentic::Imagination.settings[:dream][:journal_enabled]

                if data[:prepared_narration]
                  result = data.fetch(:prepared_narration)
                elsif data.dig(:dream_reflection, :reflection)
                  data[:journal_narrative] = data[:dream_reflection][:reflection]
                  result = { success: true, source: :mechanical, mood: :reflective, narrative: data[:journal_narrative] }
                else
                  return { status: :skipped, reason: :no_dream_content }
                end
                log.debug { "action=dream_narration status=#{result.fetch(:status, :completed)} source=#{result[:source]} mood=#{result[:mood]}" }
                result
              end

              private

              # Clients and nested calls keep their domain statuses. Only a
              # host task for this exact runner owns a task lifecycle.
              def tracked?(task_id:, **)
                return false unless task_id && defined?(Legion::Context.current_task_context)
                return false unless equal?(Legion::Extensions::Agentic::Imagination::Dream::Runners::DreamCycle)

                task = Legion::Context.current_task_context
                task && task[:task_id] == task_id && task[:runner_class] == name && task[:function].to_s == 'execute_dream_cycle'
              end

              def skipped_reason(result:, data:, **)
                return result[:reason] if result[:status] == :skipped || result[:reason] == :cycle_active
                return :no_current_observations if result[:status] == :completed && data[:empty_review] && !data[:entropy]
                return unless %i[disabled current waiting busy].include?(result[:status])

                # A full batch may have committed before a smaller remainder
                # had to wait. That work is genuine even when the tail is idle.
                result[:status] if result.dig(:phases, :compaction, :batches).zero?
              end

              def unavailable_memory(client:, tracked:, **)
                stale = tracked && @pending_flush
                discard_pending_flush!
                return { success: false, status: :skipped, reason: :stale_agenda } if stale

                # Memory is optional. An installed client that cannot open a
                # fresh store is a failure, unlike a declined retry.
                log.warn('[dream] skipping cycle: lex-agentic-memory store unavailable')
                { success: false, status: tracked && client ? :failed : :skipped, reason: :memory_not_available }
              end

              def unmeasured_identity(reason:)
                log.debug { "action=identity_entropy status=skipped reason=#{reason}" }
                { status: :skipped, meaningful: false, reason: reason, entropy: nil, classification: nil, trend: nil, in_range: nil }
              end

              # Self may drop a long question and return the first available
              # observation. That observation can belong to a different route.
              def selected_workflow_check?(review:, evidence:, chosen:)
                return false unless chosen && evidence[:questions] == [chosen]

                proposal = review[:proposal]
                return proposal.values_at(:field, :index) == [:questions, 0] if proposal.is_a?(Hash)

                review[:reflection] == chosen
              end

              def narrate_prepared(data:, narrative:)
                # Language 0.1.18 can record an already completed reply without
                # calling the model. Older hosts still use this cycle's journal.
                client = Legion::Extensions::Agentic::Language::Narrator::Client.new if defined?(Legion::Extensions::Agentic::Language::Narrator::Client)
                unless client && client.method(:narrate).parameters.include?(%i[key prepared_narrative])
                  return { success: true, source: :llm, mood: :reflective, narrative: narrative }
                end

                evidence = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.review(data: data)
                context = { tick_results: data.slice(:dream_reflection), cognitive_state: { source: :dream, evidence: evidence },
                            prior_narrations: Array(data[:previous_narrations]) }
                entry = client.narrate(**context, prepared_narrative: narrative)
                # A technical comparison cannot fall back to an unrestricted
                # rewrite of the measurements when screening declines it.
                return entry if data[:workflow_reviews]
                return entry unless entry[:status] == :deferred && entry[:reason] == :unusable_narration
                return entry unless Legion::Extensions::Agentic::Imagination.settings[:dream][:recover_rejected_reply] == true
                return entry unless Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?

                # Omitting prepared_narrative asks Language to generate from its
                # screened projection. The rejected reply never enters the prompt.
                log.warn { 'action=prepare_journal status=recovering reason=unusable_narration source=language' }
                replacement = client.narrate(**context)
                replacement[:source] == :mechanical ? entry : replacement
              end

              # Hosted cycles use fresh DreamStores. Keep one bounded receipt
              # until Memory and the journal agree. No prompts or narratives.
              def remember_pending_flush!(store:, data:, traces:)
                @pending_flush = {
                  store_id: store.object_id, session: session_identity, scope: data.fetch(:journal_scope),
                  ids: traces.map { |trace| trace.fetch(:trace_id) }, signatures: data.fetch(:signatures),
                  sources: data.fetch(:source_ids), windowed: data[:windowed], before_trace_id: data[:before_trace_id],
                  started: ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
                }
              end

              def session_identity
                # Standalone clients can run without the host session context.
                Legion::Context.current_session&.object_id if defined?(Legion::Context)
              end

              def retry_pending_flush(store:)
                receipt = @pending_flush
                unless pending_flush_current?(store: store, receipt: receipt)
                  log.warn { "action=retry_pending_flush status=skipped reason=stale_agenda traces=#{receipt[:ids].size}" }
                  discard_pending_flush!
                  return { success: false, status: :skipped, reason: :stale_agenda }
                end

                # Never reconstruct a forgotten trace or rerun inference on retry.
                if receipt[:windowed]
                  store.flush(source_ids: receipt[:sources], before_trace_id: receipt[:before_trace_id])
                else
                  store.flush
                end
                results = { consolidation_commit: { traces_written: receipt[:ids].size, dream_store_cleared: true, recovered: true } }
                data = { journal_scope: receipt[:scope], signatures: receipt[:signatures], journal_narrative: nil }
                checkpoint_journal!(results: results, phase_data: data, interrupted: false)
                log.info { "action=retry_pending_flush status=recovered traces=#{receipt[:ids].size}" }
                return shutdown_result(phases: results) if Legion::Settings[:client][:shutting_down]

                { success: true, status: :completed, phases: results }
              end

              def pending_flush_current?(store:, receipt:)
                return false unless receipt[:store_id] == store.object_id && receipt[:session] == session_identity

                age = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC) - receipt[:started]
                return false if age >= Legion::Extensions::Agentic::Imagination.settings[:dream][:partition_ttl]
                unless receipt[:scope] == Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.scope(partition: store.partition_id)
                  return false
                end

                receipt[:sources].each do |id|
                  trace = store.trace(trace_id: id)
                  return false unless trace && Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.public_input?(trace: trace)
                end

                receipt[:ids].all? do |id|
                  trace = store.trace(trace_id: id)
                  next false unless trace && trace[:partition_id] == store.partition_id && trace[:storage_tier].to_s != 'erased'

                  trace[:trace_type] == :semantic && trace[:content_payload].is_a?(Hash) && trace[:content_payload][:dream_agenda]
                end
              end

              def discard_pending_flush!
                return unless @pending_flush

                dream_store.retire_traces!(ids: @pending_flush[:ids])
                @pending_flush = nil
              end

              # Finish inference before the first agenda write. A rejected reflection
              # must leave the original agenda eligible for retry.
              def prepare_journal(results:, data:, dreams:, **)
                return { status: :deferred } if results[:agenda_formation][:status] == :deferred
                return { status: :skipped } if data[:empty_review]
                return { status: :skipped } unless Legion::Extensions::Agentic::Imagination.settings[:dream][:journal_enabled]

                supplied = data.key?(:combined_narrative)
                narrative = data.delete(:combined_narrative)
                preview = data.merge(agenda_snapshot: dreams.agenda.dup)
                if supplied
                  return { status: :deferred, reason: :empty_journal } unless narrative.is_a?(String) && narrative.valid_encoding? && !narrative.strip.empty?

                  log.info { "action=prepare_journal status=prepared source=agenda response_bytes=#{narrative.bytesize}" }
                else
                  return { status: :skipped } unless Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?

                  narrative = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.narrate_journal(
                    results: results, phase_data: preview
                  ) do |question|
                    data[:workflow_check] = question
                    preview[:workflow_check] = question
                  end
                end
                return { status: :deferred, reason: data[:workflow_reviews] ? :invalid_forecast_choice : :empty_journal } unless narrative

                # Screen before committing. A repeated entry advances evidence
                # without retaining duplicate text. Any other rejection can retry.
                entry = narrate_prepared(data: preview, narrative: narrative)
                data[:prepared_narration] = entry
                return { status: :ready, narrative: entry.fetch(:narrative) } if entry[:success]
                return { status: :skipped } if entry[:reason] == :repeated_dream

                { status: :deferred, reason: entry[:reason] }
              end

              def checkpoint_journal!(results:, phase_data:, interrupted:, **)
                return if phase_data[:empty_review]

                Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.write_entry(results: results, phase_data: phase_data)
                discard_pending_flush!
              rescue IOError, SystemCallError => e
                raise unless interrupted

                # A filesystem error must not replace the phase failure being unwound.
                handle_exception(e, level: :error, operation: :write_dream_journal)
              end

              # The host shares this runner module. Clients override these readers
              # to retain state between individual phase calls.
              def phase_data = {}

              def dream_store
                Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamStore.new
              end

              def memory
                @memory ||= Legion::Extensions::Agentic::Memory::Trace::Client.new if defined?(Legion::Extensions::Agentic::Memory::Trace::Client)
              end

              def memory_window(client:)
                return unless client

                # Memory 0.2.8 can read a bounded window. Older and injected
                # clients retain their ordinary store and flush behavior.
                return client.store unless client.method(:store).parameters.include?(%i[key window])

                limit = Legion::Extensions::Agentic::Imagination.settings[:dream][:context][:trace_limit]
                client.store(window: :dream, resume: !@pending_flush.nil?, history_limit: limit)
              end

              def identity
                @identity ||= Legion::Extensions::Agentic::Self::Identity::Client.new if defined?(Legion::Extensions::Agentic::Self::Identity::Client)
              end

              def shutdown_result(phases:, store: nil, windowed: false, **)
                # An interrupted window stays eligible on the next boot.
                store&.flush unless windowed || phases.key?(:consolidation_commit)
                log.info("[dream] deferred for shutdown after #{phases.size} phases")
                { success: false, status: :deferred, reason: :shutting_down, phases: phases }
              end

              def select_evidence(store:, traces:, unresolved:, history:, scopes:, **)
                # The 0.2.8 Memory window exposes only its visible backlog, in cursor order.
                history_ids = store.dream_history_ids if store.respond_to?(:dream_history_ids)
                selection = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.select(
                  traces: traces, unresolved: unresolved, history: history, history_ids: history_ids
                ) do |signatures, since|
                  Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.reviewed(scopes: scopes, signatures: signatures, since: since)
                end
                return selection unless selection[:prompt_too_small]

                log.warn { 'action=select_context status=rejected reason=prompt_too_small' }
                raise ArgumentError, 'dream.context.prompt_bytes cannot fit the selected evidence'
              end

              def select_context!(store:, data:, traces:, unresolved:, **)
                scope = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.scope(partition: store.partition_id)
                history = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.recent(scope: scope, partition: store.partition_id)
                scopes = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.history_scopes(scope: scope, partition: store.partition_id)
                selection = select_evidence(store: store, traces: traces, unresolved: unresolved, history: history, scopes: scopes)
                data.merge!(selection)
                data[:journal_scope] = scope
                data[:history_scopes] = scopes
                data[:reviewed_signatures] = history.last(Legion::Extensions::Agentic::Imagination.settings[:dream][:context][:selection_window])
                                                    .flat_map { |entry| entry[:signatures] }.to_set
                # Memory 0.2.8 exposes recent proposals independently of the work window.
                recent = store.dream_agenda_traces(since: nil, newest: true, scopes: scopes) if store.respond_to?(:dream_agenda_traces)
                data[:windowed] = !recent.nil?
                data[:previous_checks] = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.prior_checks(
                  traces: recent || traces, scope: scopes, newest_first: !recent.nil?
                )
                data[:compactions] = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Compaction.new(
                  scope: scope, partition: store.partition_id
                ).recent
                data[:compact] = selection[:new_evidence_count].zero? && (data[:windowed] || history.any? || agenda_history?(traces: traces))
                log.info("[dream] context selected=#{selection[:evidence].size} new=#{selection[:new_evidence_count]} " \
                         "prior_cycles=#{history.size} prior_narrations=#{selection[:previous_narrations].size} " \
                         "partner_signals=#{selection[:partner_context].size} summaries=#{data[:compactions].size} compact=#{data[:compact]}")
              end

              def agenda_history?(traces:)
                traces.any? do |row|
                  payload = row[:content_payload]
                  payload.is_a?(Hash) && payload[:dream_agenda]
                end
              end

              def compact_history(store:, results:, scope:, **)
                compactor = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Compaction.new(scope: scope, partition: store.partition_id)
                detail = compactor.run(traces: store.all_traces, store: store)
                results[:compaction] = detail
                log.info("[dream] compaction status=#{detail[:status]} batches=#{detail[:batches]} " \
                         "inputs=#{detail[:inputs]} summaries=#{detail[:summaries]}")
                { success: !%i[deferred prompt_too_small].include?(detail[:status]), status: detail[:status], reason: detail[:reason], phases: results }.compact
              end

              def unresolved_trace?(trace:, thresholds:)
                return true if trace[:unresolved] == true

                count = trace[:reinforcement_count]
                if count.zero?
                  return true if trace[:trace_type] == :episodic && trace[:emotional_intensity] >= thresholds[:episodic_intensity]
                  return true if trace[:confidence].is_a?(Numeric) && trace[:confidence] < thresholds[:low_confidence]
                  return true if trace[:emotional_intensity].is_a?(Numeric) && trace[:emotional_intensity] >= thresholds[:high_intensity]
                end

                count <= thresholds[:negative_max_reinforcements] && %i[semantic procedural].include?(trace[:trace_type]) &&
                  trace[:emotional_valence].is_a?(Numeric) && trace[:emotional_valence] < thresholds[:negative_valence]
              end

              def contradiction_verdict(trace_ids:, store:, strategy:)
                trace_a, trace_b = trace_ids.map { |id| store.trace(trace_id: id) }
                return unless trace_a && trace_b

                Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.resolve_contradiction(
                  trace_a: trace_a, trace_b: trace_b, strategy: strategy
                )
              end

              # A real, unreviewed technical finding can arrive without a new
              # human observation. Do not rerun an agenda on stale memories.
              def select_review!(data:, dreams:)
                return :agenda unless data[:new_evidence_count].zero? && dreams.agenda.empty?

                capacity = Legion::Extensions::Agentic::Imagination.settings[:dream][:agenda_max_items]
                data.merge!(evidence: [], partner_context: [], unresolved_traces: [], signatures: [], source_ids: [])
                items = review_growth!(limit: capacity, data: data, technical: true)
                data[:growth_items] = items.select { |item| item.dig(:content, :evidence) }
                if data[:growth_items].empty? && Array(data[:verified_outcomes]).empty?
                  return :compact if data[:compact] && !data[:identity_observations]

                  data[:empty_review] = true
                  log.debug { 'action=review_growth status=skipped reason=no_current_observations' }
                  return :empty
                end
                log.info { "action=review_growth status=selected findings=#{data[:growth_items].size} recoveries=#{Array(data[:verified_outcomes]).size}" }
                :growth
              end

              def proposal_capacity(data:, gaps:, remaining:, reserve:)
                raise ArgumentError, 'invalid dream growth_reserve' unless reserve.is_a?(Integer) && reserve >= 0

                measured = gaps.count { |gap| gap.dig(:content, :evidence) }
                return 0 if data.key?(:growth_items)

                # Retain at least one place for the current work.
                remaining - [reserve, measured, remaining - 1].min
              end

              def propose_checks(data:, retained:, limit:)
                return [[], false] if limit.zero?

                inputs = { unresolved_traces: Array(data[:unresolved_traces]), contradictions: Array(data[:contradictions]),
                           walk_results: Array(data[:walk_results]), entropy: data[:entropy] || {} }
                if Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?
                  config = Legion::Extensions::Agentic::Imagination.settings[:dream]
                  context = data.slice(:evidence, :compactions, :partner_context, :previous_narrations, :previous_checks, :verified_outcomes)
                  context[:include_journal] = config[:journal_enabled] && config[:combine_agenda_and_journal] && !data[:journal_scope].nil?
                  context[:agenda_snapshot] = retained
                  items = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.synthesize_agenda(
                    **inputs, context: context, limit: limit
                  ) { |narrative| data[:combined_narrative] = narrative }
                  return [items, true] if items
                end

                [Legion::Extensions::Agentic::Imagination::Dream::Helpers::Agenda.build_from_phases(**inputs), false]
              end

              def review_growth!(limit:, data:, technical: false, queued: [], **)
                return [] unless limit.positive? && defined?(Legion::Extensions::MindGrowth::Runners::DreamIdeation)

                result = Legion::Extensions::MindGrowth::Runners::DreamIdeation.dream_agenda_items
              rescue ArgumentError, NameError, TypeError, KeyError, FrozenError, IOError, SystemCallError => e
                raise e
              rescue StandardError => e
                handle_exception(e, level: :warn, operation: :dream_agenda_items)
                []
              else
                # A failure reading the optional extension may leave other
                # work available. Selection and inference failures must reach
                # the runner so the review remains pending.
                return [] unless result[:success]

                reviewed = reviewed_growth(result: result, data: data)
                recoveries = result.fetch(:recoveries, []).reject do |row|
                  Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.reviewed_recovery?(row: row, reviewed: reviewed)
                end
                items = result.fetch(:items).reject do |item|
                  receipts = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.growth_receipts(content: item.fetch(:content), recording: false)
                  receipts.any? { |key| reviewed.include?(key) }
                end
                items, recoveries = Legion::Extensions::Agentic::Imagination::Dream::Helpers::WorkflowForecast.select(
                  items: items, recoveries: recoveries, data: data, limit: limit, technical: technical
                ) do
                  Legion::Extensions::Agentic::Imagination.settings[:dream][:journal_enabled] &&
                    Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?
                end
                items, recoveries = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.admitted_growth(
                  data: data, items: items, recoveries: recoveries, queued: queued, technical: technical, limit: limit
                )
                record_recoveries!(data: data, recoveries: recoveries.first(limit))
                items.max_by(limit) { |item| [item.dig(:content, :evidence) ? 1 : 0, item.fetch(:weight)] }
              end

              # A successful tracked invocation can settle a prior technical
              # check. Its receipt is context, never a new agenda item.
              def record_recoveries!(data:, recoveries:, **)
                return if recoveries.empty?

                data[:verified_outcomes] = recoveries.map { |row| row.fetch(:description) }
                recoveries.each do |row|
                  keys = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.recovery_receipts(row: row, recording: true)
                  data[:signatures]&.concat(keys)
                end
              end

              # A tracked failure or recovery has an immutable receipt. Its
              # disappearance from the prompt does not create a new result.
              def reviewed_growth(result:, data:, **)
                reviewed = data[:reviewed_signatures] || Set.new
                return reviewed unless data[:history_scopes]

                receipts = result.fetch(:recoveries, []).each_with_object(Set.new) do |row, keys|
                  next if Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.reviewed_recovery?(row: row, reviewed: reviewed)

                  keys.merge(Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.recovery_receipts(row: row, recording: false))
                end
                result.fetch(:items).each do |item|
                  next unless item.dig(:content, :evidence)

                  keys = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.growth_receipts(content: item.fetch(:content), recording: false)
                  receipts.merge(keys) unless keys.any? { |key| reviewed.include?(key) }
                end
                unseen = receipts - reviewed
                return reviewed if unseen.empty?

                matching = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.reviewed(
                  scopes: data[:history_scopes], signatures: unseen, since: 0
                )
                reviewed.merge(matching.keys)
              end

              def promote_novel_associations(store:, data:)
                walk_results = data[:walk_results] || []
                count = 0

                threshold = Legion::Extensions::Agentic::Imagination.settings[:dream][:promotion_novelty_threshold]
                walk_results.select { |w| w[:novelty_score] && w[:novelty_score] > threshold }.each do |walk|
                  path_traces = Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker.public_path(store: store, path: walk[:path])
                  next unless path_traces

                  payloads = path_traces.filter_map { |t| summarize_trace_payload(t) }
                  next if payloads.empty?

                  result = Legion::Extensions::Apollo::Runners::Knowledge.handle_ingest(
                    content:         "Novel association discovered: #{payloads.join(' -> ')}",
                    content_type:    :association,
                    tags:            ['dream_cycle', 'association_walk', "novelty:#{walk[:novelty_score].round(2)}"],
                    source_agent:    'dream-cycle',
                    source_provider: 'legion',
                    source_channel:  'dream_association_walk',
                    context:         { path_length: walk[:path]&.size, novelty: walk[:novelty_score] }
                  )
                  count += 1 if result[:success] && result[:entry_id]
                end
                count
              end

              def promote_resolved_contradictions(data:)
                contradictions = data[:contradictions] || []
                count = 0

                contradictions.select { |c| c[:resolution] == :resolved && c[:reasoning] }.each do |contra|
                  result = Legion::Extensions::Apollo::Runners::Knowledge.handle_ingest(
                    content:         "Contradiction resolved: #{contra[:reasoning][0, 500]}",
                    content_type:    :fact,
                    tags:            ['dream_cycle', 'contradiction_resolved', "domain:#{contra[:domain]}"],
                    source_agent:    'dream-cycle',
                    source_provider: 'legion',
                    source_channel:  'dream_contradiction',
                    context:         { domain: contra[:domain], winner_id: contra[:winner_id] }
                  )
                  count += 1 if result[:success] && result[:entry_id]
                end
                count
              end

              def summarize_trace_payload(trace)
                payload = trace[:content_payload]
                case payload
                when String then payload[0, 120]
                when Hash then payload.values.first(3).map { |v| v.to_s[0, 40] }.join(', ')
                else payload.to_s[0, 120]
                end
              end
            end
          end
        end
      end
    end
  end
end
