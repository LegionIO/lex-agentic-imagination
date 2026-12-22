# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/settings'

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

              def detect(store:, **)
                traces = SCANNABLE_TYPES.flat_map { |type| store.traces_by_type(type: type) }
                threshold = Legion::Extensions::Agentic::Imagination.settings[:dream][:contradiction_valence_threshold]

                domain_groups = Hash.new { |h, k| h[k] = [] }
                traces.each do |trace|
                  trace[:domain_tags].each { |tag| domain_groups[tag] << trace }
                end

                contradictions = []
                domain_groups.each do |domain, group|
                  group.combination(2) do |a, b|
                    next unless opposing_valence?(a, b, threshold: threshold)

                    contradictions << {
                      trace_ids: [a[:trace_id], b[:trace_id]],
                      domain:    domain,
                      valence_a: a[:emotional_valence],
                      valence_b: b[:emotional_valence]
                    }
                  end
                end

                log.debug { "action=detect_contradictions traces=#{traces.size} groups=#{domain_groups.size} pairs=#{contradictions.size}" }
                contradictions
              end

              def resolve(trace_ids:, store:, strategy: Legion::Extensions::Agentic::Imagination.settings[:dream][:contradiction_resolution_strategy],
                          verdict: nil, **)
                if verdict && verdict[:resolution] == :unresolvable
                  log.debug { 'action=resolve_contradiction source=model status=unresolvable' }
                  return verdict
                end

                trace_a, trace_b = trace_ids.map { |id| store.trace(trace_id: id) }
                return { resolution: :unresolvable, trace_ids: trace_ids } unless trace_a && trace_b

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

              def opposing_valence?(trace_a, trace_b, threshold:)
                return false if trace_a[:emotional_valence].abs < threshold
                return false if trace_b[:emotional_valence].abs < threshold

                trace_a[:emotional_valence].positive? != trace_b[:emotional_valence].positive?
              end
              private_class_method :opposing_valence?
            end
          end
        end
      end
    end
  end
end
