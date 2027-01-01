# frozen_string_literal: true

require 'legion/logging'
require 'legion/extensions/agentic/imagination/dream/helpers/cycle_execution'
require 'legion/extensions/agentic/imagination/dream/helpers/journal_preparation'
require 'legion/extensions/agentic/imagination/dream/helpers/memory_commit'
require 'legion/extensions/agentic/imagination/dream/helpers/review_context'
require 'legion/extensions/agentic/imagination/dream/helpers/workflow_review'
require 'legion/extensions/agentic/imagination/dream/helpers/knowledge_promotion'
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
              include Legion::Extensions::Agentic::Imagination::Dream::Helpers::CycleExecution
              include Legion::Extensions::Agentic::Imagination::Dream::Helpers::JournalPreparation
              include Legion::Extensions::Agentic::Imagination::Dream::Helpers::MemoryCommit
              include Legion::Extensions::Agentic::Imagination::Dream::Helpers::ReviewContext
              include Legion::Extensions::Agentic::Imagination::Dream::Helpers::WorkflowReview
              include Legion::Extensions::Agentic::Imagination::Dream::Helpers::KnowledgePromotion

              extend self

              def execute_dream_cycle(identity_observations: nil, **metadata)
                tracked = tracked?(task_id: metadata[:task_id])
                data = {}
                data[:identity_observations] = identity_observations if identity_observations.is_a?(Hash) && identity_observations.any?
                result = run_cycle(data: data, tracked: tracked)
                return { **result } unless tracked

                if result[:reason] == :shutting_down || result.dig(:phases, :compaction, :reason) == :shutting_down
                  return { **result.merge(success: false, status: 'task.cancelled', reason: :shutting_down) }
                end

                reason = skipped_reason(result: result, data: data)
                return { **result } unless reason

                log.debug { "action=execute_dream_cycle status=task.skipped reason=#{reason}" }
                result.merge(success: false, status: 'task.skipped', reason: reason)
              end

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
                  live = Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker.public_path(store: store, path: wr[:path])
                  sources = Array(live).filter_map { |trace| Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.source_occurrence(trace: trace) }
                  sources = [] unless sources.size == wr[:path].size
                  wr[:source_occurrences] = sources
                  wr.merge!(Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.source_lineage(
                              occurrences: sources, paths: sources.any? ? [wr[:path].dup] : []
                            ))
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
                  originals = ids.map { |id| store.trace(trace_id: id) }
                  sources = if originals.all? { |trace| Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker.public_trace?(store: store, trace: trace) }
                              originals.filter_map { |trace| Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.source_occurrence(trace: trace) }
                            else
                              []
                            end
                  if use_llm
                    verdict = contradiction_verdict(trace_ids: ids, store: store, strategy: strategy)
                    # A late reply must not change trust or start another request during shutdown.
                    break unless Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?
                  end

                  result = Legion::Extensions::Agentic::Imagination::Dream::Helpers::ContradictionDetector.resolve(
                    trace_ids: ids, store: store, strategy: strategy, verdict: verdict
                  )
                  current = ids.map { |id| store.trace(trace_id: id) }
                  unless current.all? do |trace|
                    Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker.public_trace?(store: store, trace: trace)
                  end &&
                         Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.current_sources?(occurrences: sources, traces: current)
                    sources = []
                  end

                  dreams.record_contradiction(
                    trace_ids:  contradiction[:trace_ids],
                    domain:     contradiction[:domain],
                    resolution: result[:resolution]
                  )
                  data[:signatures] << contradiction[:signature] if data[:signatures]
                  data[:source_ids] |= ids if data[:source_ids]
                  resolutions << result.merge(
                    domain: contradiction[:domain], valence_a: contradiction[:valence_a], valence_b: contradiction[:valence_b],
                    trace_ids: ids.dup, source_occurrences: sources, interpretation: true
                  ).merge(Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.source_lineage(occurrences: sources))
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
                return { **unmeasured_identity(reason: :no_observations) } unless measurements.is_a?(Hash) && measurements.any?
                return { **unmeasured_identity(reason: :identity_not_available) } unless identity

                # Use only explicit measurements against observed dimensions.
                # Public traces, prior dreams and technical outcomes cannot supply them.
                model = identity.identity_status.fetch(:model)
                current = measurements.slice(*model.keys).select do |_, value|
                  value.is_a?(Numeric) && value.real? && value.finite? && value.between?(0, 1)
                end
                return { **unmeasured_identity(reason: :no_observations) } if current.empty?

                current.select! { |name, _| model.fetch(name).fetch(:observations).positive? }
                return { **unmeasured_identity(reason: :no_baseline) } if current.empty?

                result = identity.check_entropy(observations: current)
                return { **result } if result[:meaningful] == false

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

                promoted = promote_novel_associations(store: store, data: data) + promote_resolved_contradictions(store: store, data: data)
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
            end
          end
        end
      end
    end
  end
end
