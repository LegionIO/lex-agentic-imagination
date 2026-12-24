# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/dream/helpers/evidence'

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
                return [] if personal_store?(store: store)
                return [] unless public_trace?(store: store, trace: store.trace(trace_id: start_id))

                raw = store.walk_associations(start_id: start_id, max_hops: max_hops)

                # Recheck the source after traversal too. Paths share prefixes,
                # so read each node once during scoring and retain only its type.
                types = Hash.new do |index, id|
                  trace = store.trace(trace_id: id)
                  index[id] = public_trace?(store: store, trace: trace) ? trace[:trace_type] : nil
                end

                selected = raw.filter_map do |result|
                  path_types = result[:path].map { |id| types[id] }
                  next if path_types.include?(nil)

                  score = compute_novelty(
                    path:        result[:path],
                    depth:       result[:depth],
                    max_hops:    max_hops,
                    types:       path_types,
                    known_paths: known_paths
                  )
                  next if score < novelty_threshold

                  result.merge(novelty_score: score)
                end
                log.debug { "action=association_walk paths=#{raw.size} novel=#{selected.size} max_hops=#{max_hops} threshold=#{novelty_threshold}" }
                selected
              end

              def select_start_trace(store:, evidence: nil, **)
                dream = Legion::Extensions::Agentic::Imagination.settings[:dream]
                limit = dream[:context][:trace_limit]
                return unless limit.positive? && dream[:association_walk_hops].positive?
                return if personal_store?(store: store)

                # The audit already ranked and screened the selected projections.
                # A standalone call may have no selection to work from.
                candidates = if evidence
                               evidence.first(limit).sort_by { |row| -row[:emotional_intensity].to_f }
                             else
                               eligible = store.all_traces.lazy.select do |trace|
                                 eligible_start?(trace: trace, thresholds: dream[:unresolved]) && public_trace?(store: store, trace: trace)
                               end
                               eligible.max_by(limit) { |trace| trace[:emotional_intensity] }
                             end
                start = connected_start(store: store, candidates: candidates, thresholds: dream[:unresolved])
                log.debug do
                  "action=select_start_trace candidates=#{candidates.size} source=#{evidence ? :evidence : :store} connected=#{!start.nil?}"
                end
                return start if evidence || start

                candidates.first
              end

              # An empty edge lookup needs no second read of the full source.
              # Resolve the live source before accepting any candidate.
              def connected_start(store:, candidates:, thresholds:)
                candidates.each do |candidate|
                  id = candidate[:trace_id]
                  next unless id && public_neighbors(store: store, id: id).any?

                  trace = store.trace(trace_id: id)
                  return trace if public_trace?(store: store, trace: trace) && eligible_start?(trace: trace, thresholds: thresholds)
                end
                nil
              end

              # Apollo publication happens after other phases. Revalidate every
              # edge and endpoint instead of joining across a missing record.
              def public_path(store:, path:, **)
                hops = Legion::Extensions::Agentic::Imagination.settings[:dream][:association_walk_hops]
                return unless path.is_a?(Array) && path.size.between?(2, hops + 1) && path.uniq.size == path.size
                return if personal_store?(store: store)

                start = store.trace(trace_id: path.first)
                return unless public_trace?(store: store, trace: start)

                traces = [start]
                path.each_cons(2) do |from, to|
                  neighbor = public_neighbors(store: store, id: from).find { |trace| trace[:trace_id] == to }
                  return nil unless neighbor

                  traces << neighbor
                end
                traces
              end

              def public_neighbors(store:, id:)
                minimum = Legion::Extensions::Agentic::Memory.settings[:trace_query][:min_strength]
                # Traversal considers every edge. A query's default page can
                # contain only excluded neighbors. SQL accepts an unbounded
                # lookup, while the two in-memory indexes need an integer.
                # Standalone clients can load just one Memory backend.
                sql = defined?(Legion::Extensions::Agentic::Memory::Trace::Helpers::PostgresStore) &&
                      store.is_a?(Legion::Extensions::Agentic::Memory::Trace::Helpers::PostgresStore)
                limit = store.count unless sql
                store.associated_traces(trace_id: id, min_strength: minimum, limit: limit).select do |neighbor|
                  neighbor[:trace_id] != id && public_trace?(store: store, trace: neighbor)
                end
              end

              def personal_store?(store:)
                # Only the optional local store has an owner-bound view.
                defined?(Legion::Extensions::Agentic::Memory::Trace::Helpers::Store) &&
                  store.is_a?(Legion::Extensions::Agentic::Memory::Trace::Helpers::Store) && store.identity
              end

              def public_trace?(store:, trace:)
                trace && trace[:partition_id].to_s == store.partition_id.to_s &&
                  Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.public_input?(trace: trace)
              end

              def eligible_start?(trace:, thresholds:)
                return true if trace[:unresolved] == true
                return false unless trace[:reinforcement_count].zero?

                (trace[:trace_type] == :episodic && trace[:emotional_intensity] >= thresholds[:episodic_intensity]) ||
                  (trace[:confidence].is_a?(Numeric) && trace[:confidence] < thresholds[:low_confidence])
              end

              def compute_novelty(path:, depth:, max_hops:, types:, known_paths:)
                path_key = path.join('->')
                return 0.0 if known_paths.include?(path_key)

                depth_factor = depth / max_hops.to_f

                type_factor = types.uniq.size / path.size.to_f

                depth_weight = Legion::Extensions::Agentic::Imagination.settings[:dream][:association_depth_weight]
                ((depth_factor * depth_weight) + (type_factor * (1.0 - depth_weight))).clamp(0.0, 1.0)
              end

              private_class_method :personal_store?, :public_trace?, :public_neighbors, :connected_start, :eligible_start?, :compute_novelty
            end
          end
        end
      end
    end
  end
end
