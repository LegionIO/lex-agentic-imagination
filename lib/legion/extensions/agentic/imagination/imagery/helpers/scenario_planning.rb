# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Imagery
          module Helpers
            module ScenarioPlanning
              include Legion::Logging::Helper

              def simulation_store
                @simulation_store ||= Legion::Extensions::Agentic::Imagination::Imagery::Helpers::SimulationStore.new
              end

              def build_scenario(action, context)
                scenario = Legion::Extensions::Agentic::Imagination::Imagery::Helpers::Scenario.new(action: action, context: context)

                scenario.add_outcome(type: :success, likelihood: estimate_success_likelihood(action, context),
                                     value: estimate_positive_value(context), description: "#{action} succeeds",
                                     reversible: true)

                scenario.add_outcome(type: :failure, likelihood: estimate_failure_likelihood(action, context),
                                     value: estimate_negative_value(context), description: "#{action} fails",
                                     reversible: context.fetch(:reversible, true))

                if context[:wildcard]
                  scenario.add_outcome(type: :wildcard, likelihood: 0.1,
                                       value: context[:wildcard_value] || 0.0,
                                       description: context[:wildcard], reversible: true)
                end

                scenario
              end

              def estimate_success_likelihood(_action, context)
                base = historical_base_accuracy
                base += 0.1 if context[:familiar]
                base += 0.1 if context[:alignment].is_a?(Numeric) && context[:alignment] > 0.6
                base -= 0.1 if context[:risky]
                base.clamp(0.1, 0.9)
              end

              def historical_base_accuracy
                accuracy = simulation_store.simulation_accuracy
                return 0.5 if accuracy.nil?

                accuracy.clamp(0.2, 0.8)
              end

              def estimate_failure_likelihood(_action, context)
                1.0 - estimate_success_likelihood(nil, context)
              end

              def estimate_positive_value(context)
                (context[:positive_value] || 0.6).clamp(0.0, 1.0)
              end

              def estimate_negative_value(context)
                -(context[:negative_value] || 0.4).clamp(0.0, 1.0)
              end

              def rank_scenarios(scenarios, risk_tolerance)
                scenarios.sort_by do |s|
                  composite = s.evaluation[:composite]
                  risk_adjust = case risk_tolerance.to_sym
                                when :conservative then composite - (s.risk_score * 0.3)
                                when :aggressive   then composite + (s.expected_value * 0.2)
                                else composite
                                end
                  -risk_adjust
                end
              end

              def format_recommendation(scenario)
                {
                  action:         scenario.action,
                  composite:      scenario.evaluation[:composite],
                  expected_value: scenario.expected_value,
                  risk:           scenario.risk_score,
                  reversibility:  scenario.reversibility,
                  confidence:     classify_confidence(scenario.evaluation[:composite])
                }
              end

              def classify_confidence(composite)
                if composite >= Legion::Extensions::Agentic::Imagination::Imagery::Helpers::Constants::HIGH_CONFIDENCE
                  :high
                elsif composite >= Legion::Extensions::Agentic::Imagination::Imagery::Helpers::Constants::MEDIUM_CONFIDENCE
                  :medium
                else
                  :low
                end
              end

              def build_consequence_chain(scenario, depth)
                chain = [{ depth: 0, expected_value: scenario.expected_value, risk: scenario.risk_score }]

                depth.times do |d|
                  prev = chain.last
                  dampened_ev = prev[:expected_value] * 0.7
                  dampened_risk = prev[:risk] * 0.8
                  chain << { depth: d + 1, expected_value: dampened_ev, risk: dampened_risk }
                end

                chain
              end

              def classify_chain_valence(chain)
                total_ev = chain.sum { |c| c[:expected_value] }
                if total_ev > 0.3
                  :positive_trajectory
                elsif total_ev < -0.3
                  :negative_trajectory
                else
                  :uncertain_trajectory
                end
              end

              def mode_distribution
                dist = Hash.new(0)
                simulation_store.simulations.each { |s| dist[s[:mode]] += 1 }
                dist
              end
            end
          end
        end
      end
    end
  end
end
