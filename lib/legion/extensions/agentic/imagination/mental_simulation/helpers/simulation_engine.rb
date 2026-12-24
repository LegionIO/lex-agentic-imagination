# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/mental_simulation/helpers/simulation'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module MentalSimulation
          module Helpers
            class SimulationEngine
              include Legion::Logging::Helper

              def initialize(**)
                @simulations = {}
                @history     = []
                @capacity_lock = Mutex.new
              end

              def create_simulation(label:, domain:, **)
                max = Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:max_simulations]
                raise ArgumentError, 'invalid mental_simulation max_simulations' unless max.is_a?(Integer) && max >= 0
                return if max.zero?

                # The maintenance timer and concurrent requests share this engine.
                @capacity_lock.synchronize do
                  return if @simulations.size > max
                  return if @simulations.size == max && prune_oldest_terminal!.zero?

                  sim = Legion::Extensions::Agentic::Imagination::MentalSimulation::Helpers::Simulation.new(label: label, domain: domain)
                  @simulations[sim.id] = sim
                end
              end

              def add_simulation_step(simulation_id:, action:,
                                      predicted_outcome: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:default_predicted_outcome],
                                      confidence: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:default_confidence],
                                      risk: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:default_risk],
                                      preconditions: [], postconditions: [], **)
                sim = @simulations[simulation_id]
                return { error: :simulation_not_found } unless sim

                step = sim.add_step(
                  action:            action,
                  predicted_outcome: predicted_outcome,
                  confidence:        confidence,
                  risk:              risk,
                  preconditions:     preconditions,
                  postconditions:    postconditions
                )
                return { error: :max_steps_reached, max: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:max_steps_per_sim] } unless step

                { added: true, step_id: step.id, step_count: sim.step_count }
              end

              def run_simulation(simulation_id:, **)
                sim = @simulations[simulation_id]
                return { error: :simulation_not_found } unless sim

                sim.run!
                archive_simulation(sim)
                log.debug { "action=archive_simulation state=#{sim.state} steps=#{sim.step_count} history=#{@history.size}" }

                {
                  simulation_id:      sim.id,
                  state:              sim.state,
                  overall_confidence: sim.overall_confidence,
                  cumulative_risk:    sim.cumulative_risk,
                  confidence_label:   sim.confidence_label,
                  risk_label:         sim.risk_label,
                  favorable:          sim.favorable?,
                  step_count:         sim.step_count
                }
              end

              def abort_simulation(simulation_id:, **)
                sim = @simulations[simulation_id]
                return { error: :simulation_not_found } unless sim

                sim.abort!
                { simulation_id: sim.id, state: sim.state, aborted: true }
              end

              def assess_simulation(simulation_id:, **)
                sim = @simulations[simulation_id]
                return { error: :simulation_not_found } unless sim

                {
                  simulation_id:      sim.id,
                  label:              sim.label,
                  domain:             sim.domain,
                  state:              sim.state,
                  step_count:         sim.step_count,
                  overall_confidence: sim.overall_confidence,
                  cumulative_risk:    sim.cumulative_risk,
                  confidence_label:   sim.confidence_label,
                  risk_label:         sim.risk_label,
                  favorable:          sim.favorable?,
                  steps:              sim.steps.map(&:to_h)
                }
              end

              def favorable_simulations(**)
                @simulations.values.select(&:favorable?)
              end

              def failed_simulations(**)
                @simulations.values.select { |s| s.state == :failed }
              end

              def simulations_by_domain(domain:, **)
                sym = domain.to_sym
                @simulations.values.select { |s| s.domain == sym }
              end

              def riskiest_simulations(limit: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:report_limit], **)
                @simulations.values
                            .sort_by { |s| -s.cumulative_risk }
                            .first(limit)
              end

              def most_confident(limit: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:report_limit], **)
                @simulations.values
                            .sort_by { |s| -s.overall_confidence }
                            .first(limit)
              end

              def to_h(**)
                {
                  total_simulations: @simulations.size,
                  history_size:      @history.size,
                  favorable_count:   favorable_simulations.size,
                  failed_count:      failed_simulations.size,
                  simulations:       @simulations.values.map(&:to_h)
                }
              end

              def prune_simulations(**)
                removed = @capacity_lock.synchronize { prune_oldest_terminal! }
                log.debug { "action=prune_simulations removed=#{removed} remaining=#{@simulations.size}" }
                removed
              end

              private

              def prune_oldest_terminal!
                completed = @simulations.values.select { |sim| %i[completed failed aborted].include?(sim.state) }
                oldest = completed.min_by(&:created_at)
                return 0 unless oldest

                @simulations.delete(oldest.id) ? 1 : 0
              end

              def archive_simulation(sim)
                @history << { simulation_id: sim.id, state: sim.state, archived_at: Time.now.utc }
                excess = @history.size - Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:max_history]
                @history.shift(excess) if excess.positive?
              end
            end
          end
        end
      end
    end
  end
end
