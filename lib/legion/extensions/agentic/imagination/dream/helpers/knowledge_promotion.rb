# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/dream/helpers/evidence'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module KnowledgePromotion
              include Legion::Logging::Helper

              def promote_novel_associations(store:, data:, **)
                walk_results = data[:walk_results] || []
                count = 0

                threshold = Legion::Extensions::Agentic::Imagination.settings[:dream][:promotion_novelty_threshold]
                walk_results.select { |w| w[:novelty_score] && w[:novelty_score] > threshold }.each do |walk|
                  path_traces = Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker.public_path(store: store, path: walk[:path])
                  next unless path_traces
                  next unless Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.current_sources?(
                    occurrences: walk[:source_occurrences], traces: path_traces
                  )

                  payloads = path_traces.filter_map { |t| summarize_trace_payload(t) }
                  next if payloads.empty?

                  result = Legion::Extensions::Apollo::Runners::Knowledge.handle_ingest(
                    content:         "Novel association discovered: #{payloads.join(' -> ')}",
                    content_type:    :association,
                    tags:            ['dream_cycle', 'association_walk', "novelty:#{walk[:novelty_score].round(2)}"],
                    source_agent:    'dream-cycle',
                    source_provider: 'legion',
                    source_channel:  'dream_association_walk',
                    context:         { path_length: walk[:path]&.size, novelty: walk[:novelty_score], interpretation: true }.merge(
                      Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.source_lineage(
                        occurrences: walk[:source_occurrences], paths: [walk[:path].dup]
                      )
                    )
                  )
                  count += 1 if result[:success] == true && result[:entry_id]
                end
                count
              end

              def promote_resolved_contradictions(store:, data:, **)
                return 0 if Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker.personal_store?(store: store)

                contradictions = data[:contradictions] || []
                count = 0

                contradictions.select { |c| c[:resolution] == :resolved && c[:reasoning] }.each do |contra|
                  ids = contra[:trace_ids]
                  next unless ids.is_a?(Array) && ids.size == 2 && ids.uniq.size == 2

                  traces = ids.map { |id| store.trace(trace_id: id) }
                  unless traces.all? { |trace| Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker.public_trace?(store: store, trace: trace) }
                    next
                  end
                  next unless Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.current_sources?(
                    occurrences: contra[:source_occurrences], traces: traces
                  )

                  result = Legion::Extensions::Apollo::Runners::Knowledge.handle_ingest(
                    content:         "Contradiction interpretation: #{contra[:reasoning][0, 500]}",
                    content_type:    :concept,
                    tags:            ['dream_cycle', 'contradiction_resolved', "domain:#{contra[:domain]}"],
                    source_agent:    'dream-cycle',
                    source_provider: 'legion',
                    source_channel:  'dream_contradiction',
                    context:         { domain: contra[:domain], winner_id: contra[:winner_id], interpretation: true }.merge(
                      Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.source_lineage(occurrences: contra[:source_occurrences])
                    )
                  )
                  count += 1 if result[:success] == true && result[:entry_id]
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
