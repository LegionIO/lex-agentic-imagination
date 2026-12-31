# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module ReviewContext
              include Legion::Logging::Helper

              def phase_data = {}

              def dream_store
                Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamStore.new
              end

              def memory
                @memory ||= Legion::Extensions::Agentic::Memory::Trace::Client.new if defined?(Legion::Extensions::Agentic::Memory::Trace::Client)
              end

              def memory_window(client:, **)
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

              def agenda_history?(traces:, **)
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

              def unresolved_trace?(trace:, thresholds:, **)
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
            end
          end
        end
      end
    end
  end
end
