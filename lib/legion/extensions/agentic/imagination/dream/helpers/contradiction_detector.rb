# frozen_string_literal: true

require 'digest/sha2'
require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/dream/helpers/evidence'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module ContradictionDetector
              extend Legion::Logging::Helper

              SCANNABLE_TYPES = %i[trust semantic].freeze

              module_function

              def detect(store:, reviewed: nil, **)
                config = Legion::Extensions::Agentic::Imagination.settings[:dream]
                limit = config[:contradiction_pair_limit]
                raise ArgumentError, 'invalid dream contradiction_pair_limit' unless limit.is_a?(Integer) && limit >= 0
                return [] if limit.zero?

                traces = SCANNABLE_TYPES.flat_map { |type| store.traces_by_type(type: type) }
                domain_groups = eligible_groups(traces: traces, threshold: config[:contradiction_valence_threshold])

                contradictions = []
                seen = Set.new
                domain_groups.each do |domain, group|
                  positive, negative = group.partition { |trace| trace[:emotional_valence].positive? }
                  positive.product(negative) do |a, b|
                    signature = Digest::SHA256.hexdigest([a[:trace_id], b[:trace_id]].join(':'))
                    next if reviewed&.include?(signature) || !seen.add?(signature)

                    contradictions << {
                      signature: signature,
                      trace_ids: [a[:trace_id], b[:trace_id]],
                      domain:    domain,
                      valence_a: a[:emotional_valence],
                      valence_b: b[:emotional_valence]
                    }
                    break if contradictions.size == limit
                  end
                  break if contradictions.size == limit
                end

                log.debug { "action=detect_contradictions traces=#{traces.size} groups=#{domain_groups.size} pairs=#{contradictions.size}" }
                contradictions
              end

              def eligible_groups(traces:, threshold:)
                groups = Hash.new { |h, tag| h[tag] = [] }
                traces.each do |trace|
                  next if trace[:emotional_valence].abs < threshold
                  next unless Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.public_input?(trace: trace)

                  trace[:domain_tags].uniq.each { |tag| groups[tag] << trace }
                end
                groups
              end
              private_class_method :eligible_groups

              def resolve(trace_ids:, store:, strategy: Legion::Extensions::Agentic::Imagination.settings[:dream][:contradiction_resolution_strategy],
                          verdict: nil, **)
                if verdict && verdict[:resolution] == :unresolvable
                  log.debug { 'action=resolve_contradiction source=model status=unresolvable' }
                  return verdict
                end

                trace_a, trace_b = trace_ids.map { |id| store.trace(trace_id: id) }
                # A source can be deleted or reclassified while inference runs.
                unless [trace_a, trace_b].all? { |trace| trace && Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.public_input?(trace: trace) }
                  return { resolution: :unresolvable, trace_ids: trace_ids }
                end

                if verdict
                  winner, loser = verdict[:winner_id] == trace_a[:trace_id] ? [trace_a, trace_b] : [trace_b, trace_a]
                else
                  score_a = resolution_score(trace_a, strategy.to_sym)
                  score_b = resolution_score(trace_b, strategy.to_sym)
                  margin = Legion::Extensions::Agentic::Imagination.settings[:dream][:contradiction_resolution_margin]
                  return { resolution: :unresolvable, trace_ids: trace_ids } if (score_a - score_b).abs <= margin

                  winner, loser = score_a > score_b ? [trace_a, trace_b] : [trace_b, trace_a]
                end

                now = Time.now.utc
                change = Legion::Extensions::Agentic::Imagination.settings[:dream][:contradiction_strength_change]
                winner[:strength]         = [winner[:strength] + change, 1.0].min
                winner[:peak_strength]    = [winner[:peak_strength], winner[:strength]].max
                winner[:last_reinforced]  = now

                loser[:strength] = [loser[:strength] - change, 0.0].max
                store.write_trace(trace: winner)
                store.write_trace(trace: loser)

                log.debug { "action=resolve_contradiction source=#{verdict ? :model : :mechanical} status=resolved strategy=#{strategy}" }
                verdict || { resolution: :resolved, winner_id: winner[:trace_id], loser_id: loser[:trace_id] }
              end

              def resolution_score(trace, strategy)
                recency   = 1.0 / (1.0 + (Time.now.utc - trace[:last_reinforced]))
                intensity = trace[:emotional_intensity]
                key = %i[recency_weighted intensity_weighted].include?(strategy) ? strategy : :balanced
                weight = Legion::Extensions::Agentic::Imagination.settings[:dream][:contradiction_recency_weights][key]
                (recency * weight) + (intensity * (1.0 - weight))
              end
              private_class_method :resolution_score
            end
          end
        end
      end
    end
  end
end
