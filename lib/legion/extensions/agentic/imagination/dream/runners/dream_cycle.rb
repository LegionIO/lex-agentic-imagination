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

              def execute_dream_cycle(**)
                return shutdown_result(phases: {}) if Legion::Settings[:client][:shutting_down]

                store = memory&.store
                unless store
                  log.warn('[dream] skipping cycle: lex-agentic-memory store unavailable')
                  return { success: false, status: :skipped, reason: :memory_not_available }
                end

                if store.is_a?(Legion::Extensions::Agentic::Memory::Trace::Helpers::Store) && store.identity
                  return { success: false, status: :skipped, reason: :personal_store }
                end

                # A cache store may have been populated by another runner.
                store.reload if store.is_a?(Legion::Extensions::Agentic::Memory::Trace::Helpers::CacheStore)
                run_phases(store: store, data: phase_data.clear, dreams: dream_store)
              end

              def run_phases(store:, data:, dreams:, **)
                results = {}
                log.info('[dream] cycle starting')
                Legion::Extensions::Agentic::Imagination::Dream::Helpers::Constants::DREAM_CYCLE_PHASES.each do |phase|
                  log.debug("[dream] starting phase: #{phase}")
                  results[phase] = public_send(:"phase_#{phase}", store: store, data: data, dreams: dreams)
                  break if Legion::Settings[:client][:shutting_down]

                  if phase == :memory_audit && data[:compact]
                    store.flush
                    return compact_history(store: store, results: results, scope: data[:journal_scope])
                  end
                  if phase == :agenda_formation && results[phase][:status] == :deferred
                    store.flush
                    return { success: false, status: :deferred, phases: results }
                  end
                rescue IOError, SystemCallError, Timeout::Error => e
                  handle_exception(e, level: :error, operation: phase)
                  results[phase] = { error: e.message }
                end
                store.flush
                return shutdown_result(phases: results) if Legion::Settings[:client][:shutting_down]

                Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.write_entry(results: results, phase_data: data)

                log.info("[dream] cycle complete: #{results.keys.join(', ')}")
                { success: results.values.none? { |result| result.key?(:error) }, status: :completed, phases: results }
              end

              private :run_phases

              def phase_memory_audit(store: memory.store, data: phase_data, **)
                dream = Legion::Extensions::Agentic::Imagination.settings[:dream]
                initial_strength = Legion::Extensions::Agentic::Memory.settings[:trace][:starting_strengths][:episodic]
                # Memory's Decay and TierMigration actors own maintenance.
                traces = store.all_traces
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

                log.debug("[dream] memory_audit: maintenance=background candidates=#{candidates.size} unresolved=#{unresolved.size}")
                {
                  maintenance:              :background,
                  decayed:                  0,
                  pruned:                   0,
                  migrated:                 0,
                  consolidation_candidates: candidates.size,
                  unresolved_count:         unresolved.size
                }
              end

              def phase_association_walk(store: memory.store, data: phase_data, dreams: dream_store, **)
                start_trace = Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker.select_start_trace(store: store)

                unless start_trace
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
                log.debug("[dream] association_walk: start=#{start_trace[:trace_id][0..7]} results=#{results.size}")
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
                log.debug("[dream] contradiction_resolution: detected=#{detected.size} " \
                          "resolved=#{resolved_count} llm=#{use_llm}")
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
                log.debug("[dream] identity_entropy: #{result[:classification]} trend=#{result[:trend]}")
                result
              end

              def phase_agenda_formation(data: phase_data, dreams: dream_store, **)
                dreams.expire_stale!
                capacity = Legion::Extensions::Agentic::Imagination.settings[:dream][:agenda_max_items]
                remaining = capacity - dreams.agenda.size
                return { agenda_items: dreams.agenda.size } unless remaining.positive?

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

                return { status: :deferred, agenda_items: dreams.agenda.size } if items == :deferred || Legion::Settings[:client][:shutting_down]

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
                log.debug("[dream] agenda_formation: #{count} items (llm=#{synthesized}) architectural_gaps=#{gaps.size}")
                { agenda_items: count }
              end

              def phase_consolidation_commit(store: memory.store, data: phase_data, dreams: dream_store, **)
                dreams.expire_stale!
                data[:agenda_snapshot] = dreams.agenda.dup
                traces = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Agenda.to_semantic_traces(
                  agenda_items: dreams.agenda, partition_id: store.partition_id
                )
                written = 0
                traces.each do |trace|
                  unless store.write_trace(trace: trace)
                    dreams.agenda.shift(written)
                    return { traces_written: written, dream_store_cleared: false, error: :trace_write_failed }
                  end

                  written += 1
                end

                # A proposed check cannot resolve its source observation.
                dreams.clear
                log.info("[dream] consolidation_commit: #{written} traces written to memory")
                { traces_written: written, dream_store_cleared: true }
              end

              def phase_knowledge_promotion(store: memory&.store, data: phase_data, **)
                return { status: :skipped, reason: :apollo_unavailable } unless defined?(Legion::Extensions::Apollo::Runners::Knowledge)

                promoted = promote_novel_associations(store: store, data: data) + promote_resolved_contradictions(data: data)
                log.debug("[dream] knowledge_promotion: promoted=#{promoted}")
                { promoted: promoted }
              end

              def phase_dream_reflection(data: phase_data, **)
                return { status: :skipped, reason: :extension_not_loaded } unless defined?(Legion::Extensions::Agentic::Self::Reflection::Client)

                result = Legion::Extensions::Agentic::Self::Reflection::Client.new.reflect(tick_results: data)
                data[:dream_health] = result[:cognitive_health]
                log.debug("[dream] dream_reflection: health=#{result[:cognitive_health]} reflections=#{result[:reflections_generated]}")
                result
              end

              def phase_dream_narration(data: phase_data, **)
                return { status: :skipped, reason: :extension_not_loaded } unless defined?(Legion::Extensions::Agentic::Language::Narrator::Client)

                result = Legion::Extensions::Agentic::Language::Narrator::Client.new.narrate(tick_results: data, cognitive_state: { source: :dream })
                log.debug("[dream] dream_narration: mood=#{result[:mood]}")
                result
              end

              private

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
                data.merge!(selection)
                data[:journal_scope] = scope
                data[:compactions] = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Compaction.new(scope: scope).recent
                data[:compact] = selection[:new_evidence_count].zero? && (history.any? || traces.any? do |row|
                  payload = row[:content_payload]
                  payload.is_a?(Hash) && payload[:dream_agenda]
                end)
                log.info("[dream] context selected=#{selection[:evidence].size} new=#{selection[:new_evidence_count]} " \
                         "prior_narrations=#{selection[:previous_narrations].size} partner_signals=#{selection[:partner_context].size}")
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
                  path_traces = walk[:path]&.filter_map { |id| store.trace(trace_id: id) }
                  next if path_traces.size < 2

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
