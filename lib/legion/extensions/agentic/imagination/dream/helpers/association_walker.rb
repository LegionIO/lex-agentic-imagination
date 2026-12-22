# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module AssociationWalker
              extend Legion::Logging::Helper

              module_function

              def walk(store:, start_id:, max_hops: Legion::Extensions::Agentic::Imagination.settings[:dream][:association_walk_hops],
                       novelty_threshold: Legion::Extensions::Agentic::Imagination.settings[:dream][:association_novelty_threshold],
                       known_paths: Set.new, **)
                return [] unless max_hops.positive?

                raw = store.walk_associations(start_id: start_id, max_hops: max_hops)

                selected = raw.filter_map do |result|
                  score = compute_novelty(
                    path:        result[:path],
                    depth:       result[:depth],
                    max_hops:    max_hops,
                    store:       store,
                    known_paths: known_paths
                  )
                  next if score < novelty_threshold

                  result.merge(novelty_score: score)
                end
                log.debug { "action=association_walk paths=#{raw.size} novel=#{selected.size} max_hops=#{max_hops} threshold=#{novelty_threshold}" }
                selected
              end

              def select_start_trace(store:, **)
                # Prefer episodic unresolved traces, fall back to any high-intensity unresolved
                thresholds = Legion::Extensions::Agentic::Imagination.settings[:dream][:unresolved]
                candidates = store.all_traces.select do |t|
                  t[:unresolved] == true ||
                    (t[:trace_type] == :episodic && t[:reinforcement_count].zero? && t[:emotional_intensity] >= thresholds[:episodic_intensity]) ||
                    (t[:confidence].is_a?(Numeric) && t[:confidence] < thresholds[:low_confidence] && t[:reinforcement_count].zero?)
                end
                log.debug { "action=select_start_trace candidates=#{candidates.size}" }
                candidates.max_by { |t| t[:emotional_intensity] }
              end

              def compute_novelty(path:, depth:, max_hops:, store:, known_paths:)
                path_key = path.join('->')
                return 0.0 if known_paths.include?(path_key)

                depth_factor = depth / max_hops.to_f

                type_diversity = path.filter_map { |id| store.trace(trace_id: id)&.dig(:trace_type) }.uniq.size
                type_factor    = type_diversity / path.size.to_f

                depth_weight = Legion::Extensions::Agentic::Imagination.settings[:dream][:association_depth_weight]
                ((depth_factor * depth_weight) + (type_factor * (1.0 - depth_weight))).clamp(0.0, 1.0)
              end

              private_class_method :compute_novelty
            end
          end
        end
      end
    end
  end
end
