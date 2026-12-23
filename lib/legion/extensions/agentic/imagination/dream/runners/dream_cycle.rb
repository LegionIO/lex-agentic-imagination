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

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Runners
            module DreamCycle
              include Legion::Logging::Helper
              extend self

              ADMISSION_LOCK = Mutex.new
              private_constant :ADMISSION_LOCK

              def execute_dream_cycle(**)
                return shutdown_result(phases: {}) if Legion::Settings[:client][:shutting_down]

                admitted = ADMISSION_LOCK.synchronize do
                  next false if @cycle_active

                  @cycle_active = true
                end
                unless admitted
                  log.debug { 'action=execute_dream_cycle status=deferred reason=cycle_active' }
                  return { success: false, status: :deferred, reason: :cycle_active }
                end

                started = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC, :millisecond)

                store = memory&.store
                unless store
                  discard_pending_flush!
                  log.warn('[dream] skipping cycle: lex-agentic-memory store unavailable')
                  return { success: false, status: :skipped, reason: :memory_not_available }
                end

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
                run_phases(store: store, data: {}, dreams: draft, pending: prior)
              rescue StandardError => e
                log.warn { "action=execute_dream_cycle status=failed error_class=#{e.class} pending_flush=#{!@pending_flush.nil?}" }
                raise
              ensure
                ADMISSION_LOCK.synchronize { @cycle_active = false } if admitted
                log.debug { "action=execute_dream_cycle elapsed_ms=#{::Process.clock_gettime(::Process::CLOCK_MONOTONIC, :millisecond) - started}" } if started
              end

              def run_phases(store:, data:, dreams:, pending:, **)
                results = {}
                reflection = {}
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

                    if phase == :memory_audit && data[:compact] && dreams.agenda.empty?
                      store.flush
                      return compact_history(store: store, results: results, scope: data[:journal_scope])
                    end
                    next unless phase == :agenda_formation

                    reflection = prepare_journal(results: results, data: data, dreams: dreams)
                    break if Legion::Settings[:client][:shutting_down]
                    next unless reflection[:status] == :deferred

                    log.warn { "action=prepare_journal status=deferred reason=#{reflection.fetch(:reason, :agenda_deferred)}" }
                    store.flush
                    return reflection.merge(success: false, phases: results)
                  end
                  interrupted = false
                ensure
                  # Once Memory has accepted the batch, record its signatures even if
                  # shutdown or a later phase interrupts us. Explicit nil skips inference.
                  if committed
                    phase_data = data.merge(journal_narrative: reflection[:narrative])
                    checkpoint_journal!(results: results, phase_data: phase_data, interrupted: interrupted)
                  end
                end
                store.flush unless committed
                return shutdown_result(phases: results) if Legion::Settings[:client][:shutting_down]

                log.info("[dream] cycle complete: #{results.keys.join(', ')}")
                { success: true, status: :completed, phases: results }
              end

              private :run_phases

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
                log.debug { "[dream] association_walk: start=#{start_trace[:trace_id][0..7]} results=#{results.size}" }
                { walk_results: results, start_trace: start_trace[:trace_id] }
              end

              def phase_contradiction_resolution(store: memory.store, data: phase_data, dreams: dream_store, **)
                detected = Legion::Extensions::Agentic::Imagination::Dream::Helpers::ContradictionDetector.detect(store: store)
                use_llm = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?
                strategy = Legion::Extensions::Agentic::Imagination.settings[:dream][:contradiction_resolution_strategy]

                resolutions = detected.map do |contradiction|
                  ids = contradiction[:trace_ids]
                  verdict = contradiction_verdict(trace_ids: ids, store: store, strategy: strategy) if use_llm
                  result = Legion::Extensions::Agentic::Imagination::Dream::Helpers::ContradictionDetector.resolve(
                    trace_ids: ids, store: store, strategy: strategy, verdict: verdict
                  )

                  dreams.record_contradiction(
                    trace_ids:  contradiction[:trace_ids],
                    domain:     contradiction[:domain],
                    resolution: result[:resolution]
                  )
                  result.merge(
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

              def phase_identity_entropy_check(data: phase_data, dreams: dream_store, **)
                unless identity
                  log.warn('[dream] skipping identity_entropy_check: lex-agentic-self not available')
                  return { status: :skipped, reason: :identity_not_available }
                end

                result = identity.check_entropy(observations: {})
                dreams.record_entropy(
                  entropy:        result[:entropy],
                  classification: result[:classification],
                  trend:          result[:trend]
                )
                data[:entropy] = result
                log.debug { "[dream] identity_entropy: #{result[:classification]} trend=#{result[:trend]}" }
                result
              end

              def phase_agenda_formation(data: phase_data, dreams: dream_store, pending: dreams, **)
                dreams.expire_stale!
                if pending.pending_writes? || (data[:compact] && !dreams.agenda.empty?)
                  log.debug { "action=agenda_formation status=reused agenda_items=#{dreams.agenda.size} pending_writes=#{pending.pending_writes?}" }
                  return { agenda_items: dreams.agenda.size }
                end

                capacity = Legion::Extensions::Agentic::Imagination.settings[:dream][:agenda_max_items]
                remaining = capacity - dreams.agenda.size
                unless remaining.positive?
                  log.debug { "action=agenda_formation status=skipped reason=full capacity=#{capacity}" }
                  return { agenda_items: dreams.agenda.size }
                end

                unresolved = data[:unresolved_traces] || []
                contradictions = data[:contradictions] || []
                walk_results  = data[:walk_results] || []
                entropy       = data[:entropy] || {}

                # Try LLM-synthesized agenda first
                items = if Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?
                          Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.synthesize_agenda(
                            unresolved_traces: unresolved,
                            context:           data.slice(:evidence, :compactions, :partner_context, :previous_narrations),
                            contradictions:    contradictions,
                            walk_results:      walk_results,
                            entropy:           entropy,
                            limit:             remaining
                          )
                        end

                if items == :deferred || Legion::Settings[:client][:shutting_down]
                  log.debug { 'action=agenda_formation status=deferred' }
                  return { status: :deferred, agenda_items: dreams.agenda.size }
                end

                synthesized = !items.nil?
                # Mechanical fallback
                items ||= Legion::Extensions::Agentic::Imagination::Dream::Helpers::Agenda.build_from_phases(
                  unresolved_traces: unresolved,
                  contradictions:    contradictions,
                  walk_results:      walk_results,
                  entropy:           entropy
                )

                # Keep architecture work from evicting the dream's own observations.
                items = items.first(remaining)
                gaps = growth_agenda_items(limit: remaining - items.size)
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
                  agenda_items: snapshot, partition_id: store.partition_id
                )
                staged = snapshot.zip(traces).map do |item, trace|
                  pending.stage_trace!(item: item, trace: trace)
                end
                accepted = staged.take_while { |trace| store.write_trace(trace: trace) }

                # SQLite and cache writes can fail at flush. An in-memory or
                # write-through store may return false or nil on a normal flush.
                if @cycle_active && accepted.any? && accepted.size == snapshot.size &&
                   store.is_a?(Legion::Extensions::Agentic::Memory::Trace::Helpers::Store)
                  remember_pending_flush!(store: store, data: data, traces: accepted)
                end
                store.flush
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

                result = Legion::Extensions::Agentic::Self::Reflection::Client.new.reflect(tick_results: data)
                data[:dream_health] = result[:cognitive_health]
                log.debug { "[dream] dream_reflection: health=#{result[:cognitive_health]} reflections=#{result[:reflections_generated]}" }
                result
              end

              def phase_dream_narration(data: phase_data, **)
                return { status: :skipped, reason: :extension_not_loaded } unless defined?(Legion::Extensions::Agentic::Language::Narrator::Client)

                result = Legion::Extensions::Agentic::Language::Narrator::Client.new.narrate(tick_results: data, cognitive_state: { source: :dream })
                log.debug { "[dream] dream_narration: mood=#{result[:mood]}" }
                result
              end

              private

              # Hosted cycles use fresh DreamStores. Keep one bounded receipt
              # until Memory and the journal agree. No prompts or narratives.
              def remember_pending_flush!(store:, data:, traces:)
                @pending_flush = {
                  store_id: store.object_id, session: session_identity, scope: data.fetch(:journal_scope),
                  ids: traces.map { |trace| trace.fetch(:trace_id) }, signatures: data.fetch(:signatures),
                  sources: data.fetch(:evidence).map { |row| row.fetch(:trace_id) },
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
                store.flush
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
                return { status: :skipped } unless Legion::Extensions::Agentic::Imagination.settings[:dream][:journal_enabled] &&
                                                   Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?

                narrative = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.narrate_journal(
                  results: results, phase_data: data.merge(agenda_snapshot: dreams.agenda.dup)
                )
                return { status: :deferred, reason: :empty_journal } unless narrative

                { status: :ready, narrative: narrative }
              end

              def checkpoint_journal!(results:, phase_data:, interrupted:, **)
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

              def identity
                @identity ||= Legion::Extensions::Agentic::Self::Identity::Client.new if defined?(Legion::Extensions::Agentic::Self::Identity::Client)
              end

              def shutdown_result(phases:, **)
                log.info("[dream] deferred for shutdown after #{phases.size} phases")
                { success: false, status: :deferred, reason: :shutting_down, phases: phases }
              end

              def select_context!(store:, data:, traces:, unresolved:, **)
                scope = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.scope(partition: store.partition_id)
                history = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.recent(scope: scope, partition: store.partition_id)
                selection = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.select(
                  traces: traces, unresolved: unresolved, history: history
                )
                if selection[:prompt_too_small]
                  log.warn { 'action=select_context status=rejected reason=prompt_too_small' }
                  raise ArgumentError, 'dream.context.prompt_bytes cannot fit the selected evidence'
                end

                data.merge!(selection)
                data[:journal_scope] = scope
                data[:compactions] = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Compaction.new(scope: scope).recent
                data[:compact] = selection[:new_evidence_count].zero? && (history.any? || traces.any? do |row|
                  payload = row[:content_payload]
                  payload.is_a?(Hash) && payload[:dream_agenda]
                end)
                log.info("[dream] context selected=#{selection[:evidence].size} new=#{selection[:new_evidence_count]} " \
                         "prior_cycles=#{history.size} prior_narrations=#{selection[:previous_narrations].size} " \
                         "partner_signals=#{selection[:partner_context].size} summaries=#{data[:compactions].size} compact=#{data[:compact]}")
              end

              def compact_history(store:, results:, scope:, **)
                compactor = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Compaction.new(scope: scope)
                detail = compactor.run(traces: store.all_traces)
                results[:compaction] = detail
                log.info("[dream] compaction status=#{detail[:status]} batches=#{detail[:batches]} " \
                         "inputs=#{detail[:inputs]} summaries=#{detail[:summaries]}")
                { success: !%i[deferred prompt_too_small].include?(detail[:status]), status: detail[:status], phases: results }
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

              def growth_agenda_items(limit:, **)
                return [] unless limit.positive? && defined?(Legion::Extensions::MindGrowth::Runners::DreamIdeation)

                result = Legion::Extensions::MindGrowth::Runners::DreamIdeation.dream_agenda_items
                return [] unless result[:success]

                result.fetch(:items).max_by(limit) { |item| item.fetch(:weight) }
              rescue ArgumentError, NameError, TypeError, KeyError, FrozenError => e
                raise e
              rescue StandardError => e
                handle_exception(e, level: :warn, operation: :dream_agenda_items)
                []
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
