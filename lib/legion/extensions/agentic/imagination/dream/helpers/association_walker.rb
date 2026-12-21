# frozen_string_literal: true

require 'legion/extensions/agentic/imagination/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module AssociationWalker
              module_function

              def walk(store:, start_id:, max_hops: Legion::Extensions::Agentic::Imagination.settings[:dream][:association_walk_hops],
                       novelty_threshold: Legion::Extensions::Agentic::Imagination.settings[:dream][:association_novelty_threshold],
                       known_paths: Set.new, **)
                return [] unless max_hops.positive?

                raw = store.walk_associations(start_id: start_id, max_hops: max_hops)

                raw.filter_map do |result|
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
              end

              def select_start_trace(store:, **)
                # Prefer episodic unresolved traces, fall back to any high-intensity unresolved
                candidates = store.all_traces.select do |t|
                  t[:unresolved] == true ||
                    (t[:trace_type] == :episodic && t[:reinforcement_count].zero? && t[:emotional_intensity] >= 0.5) ||
                    (t[:confidence].is_a?(Numeric) && t[:confidence] < 0.4 && t[:reinforcement_count].zero?)
                end
                candidates.max_by { |t| t[:emotional_intensity] }
              end

              def compute_novelty(path:, depth:, max_hops:, store:, known_paths:)
                path_key = path.join('->')
                return 0.0 if known_paths.include?(path_key)

                depth_factor = depth / max_hops.to_f

                type_diversity = path.filter_map { |id| store.trace(trace_id: id)&.dig(:trace_type) }.uniq.size
                type_factor    = type_diversity / path.size.to_f

                ((depth_factor * 0.4) + (type_factor * 0.6)).clamp(0.0, 1.0)
              end

              private_class_method :compute_novelty
            end
          end
        end
      end
    end
  end
end
