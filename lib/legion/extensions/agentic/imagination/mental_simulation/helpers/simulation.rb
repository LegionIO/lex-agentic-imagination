# frozen_string_literal: true

require 'securerandom'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/mental_simulation/helpers/constants'
require 'legion/extensions/agentic/imagination/mental_simulation/helpers/simulation_step'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module MentalSimulation
          module Helpers
            class Simulation
              attr_reader :id, :label, :domain, :steps, :state, :created_at, :completed_at

              def initialize(label:, domain:, **)
                @id           = SecureRandom.uuid
                @label        = label
                @domain       = domain.to_sym
                @steps        = []
                @state        = :pending
                @created_at   = Time.now.utc
                @completed_at = nil
              end

              def add_step(action:, predicted_outcome: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:default_predicted_outcome],
                           confidence: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:default_confidence],
                           risk: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:default_risk],
                           preconditions: [], postconditions: [], **)
                return if @steps.size >= Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:max_steps_per_sim]

                step = Legion::Extensions::Agentic::Imagination::MentalSimulation::Helpers::SimulationStep.new(
                  action:            action,
                  predicted_outcome: predicted_outcome,
                  confidence:        confidence,
                  risk:              risk,
                  preconditions:     preconditions,
                  postconditions:    postconditions
                )
                @steps << step
                step
              end

              def run!(**)
                @state = :running
                threshold = Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:abort_confidence]
                return abort! if @steps.any? { |step| step.predicted_outcome == :failure && step.confidence > threshold }

                @state = acceptable? ? :completed : :failed
                @completed_at = Time.now.utc
                self
              end

              def abort!(**)
                @state        = :aborted
                @completed_at = Time.now.utc
                self
              end

              def overall_confidence(**)
                return 0.0 if @steps.empty?

                @steps.reduce(1.0) { |prod, step| prod * step.confidence }
              end

              def cumulative_risk(**)
                return 0.0 if @steps.empty?

                1.0 - @steps.reduce(1.0) { |prod, step| prod * (1.0 - step.risk) }
              end

              def favorable?(**)
                @state == :completed && acceptable?
              end

              def confidence_label(**)
                labels = Legion::Extensions::Agentic::Imagination::MentalSimulation::Helpers::Constants::CONFIDENCE_LABELS
                labels.find { |range, _| range.cover?(overall_confidence) }.last
              end

              def risk_label(**)
                labels = Legion::Extensions::Agentic::Imagination::MentalSimulation::Helpers::Constants::RISK_LABELS
                labels.find { |range, _| range.cover?(cumulative_risk) }.last
              end

              def step_count(**)
                @steps.size
              end

              def to_h(**)
                {
                  id:                 @id,
                  label:              @label,
                  domain:             @domain,
                  state:              @state,
                  step_count:         step_count,
                  overall_confidence: overall_confidence,
                  cumulative_risk:    cumulative_risk,
                  confidence_label:   confidence_label,
                  risk_label:         risk_label,
                  favorable:          favorable?,
                  steps:              @steps.map(&:to_h),
                  created_at:         @created_at,
                  completed_at:       @completed_at
                }
              end

              private

              def acceptable?
                simulation = Legion::Extensions::Agentic::Imagination.settings[:mental_simulation]
                overall_confidence >= simulation[:min_confidence] && cumulative_risk < simulation[:risk_threshold]
              end
            end
          end
        end
      end
    end
  end
end
