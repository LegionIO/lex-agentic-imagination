# frozen_string_literal: true

require 'legion/logging'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/mental_simulation/helpers/simulation_engine'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module MentalSimulation
          module Runners
            module MentalSimulation
              include Legion::Logging::Helper
              extend self

              ENGINE_INIT_LOCK = Mutex.new
              private_constant :ENGINE_INIT_LOCK

              def create_mental_simulation(label:, domain:, **)
                sim = engine.create_simulation(label: label, domain: domain)
                unless sim
                  max = Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:max_simulations]
                  log.debug { "action=create_mental_simulation status=skipped reason=capacity limit=#{max}" }
                  return { success: false, error: :max_simulations_reached, max: max }
                end

                log.debug { "[mental_simulation] created simulation id=#{sim.id[0..7]} label=#{label} domain=#{domain}" }
                { simulation_id: sim.id, label: sim.label, domain: sim.domain, state: sim.state }
              end

              def add_simulation_step(simulation_id:, action:,
                                      predicted_outcome: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:default_predicted_outcome],
                                      confidence: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:default_confidence],
                                      risk: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:default_risk],
                                      preconditions: [], postconditions: [], **)
                result = engine.add_simulation_step(
                  simulation_id:     simulation_id,
                  action:            action,
                  predicted_outcome: predicted_outcome,
                  confidence:        confidence,
                  risk:              risk,
                  preconditions:     preconditions,
                  postconditions:    postconditions
                )
                log.debug { "[mental_simulation] add_step sim=#{simulation_id[0..7]} action=#{action} result=#{result[:added]}" }
                result
              end

              def run_mental_simulation(simulation_id:, **)
                result = engine.run_simulation(simulation_id: simulation_id)
                if result[:error]
                  log.warn("[mental_simulation] run failed: #{result[:error]}")
                else
                  log.info("[mental_simulation] ran sim=#{simulation_id[0..7]} " \
                           "state=#{result[:state]} favorable=#{result[:favorable]}")
                end
                result
              end

              def abort_mental_simulation(simulation_id:, **)
                result = engine.abort_simulation(simulation_id: simulation_id)
                log.info { "[mental_simulation] action=abort sim=#{simulation_id[0..7]} state=#{result[:state]} error=#{result[:error]}" }
                result
              end

              def assess_mental_simulation(simulation_id:, **)
                result = engine.assess_simulation(simulation_id: simulation_id)
                log.debug { "[mental_simulation] assessed sim=#{simulation_id[0..7]} steps=#{result[:step_count]}" }
                result
              end

              def favorable_simulations_report(**)
                sims = engine.favorable_simulations
                log.debug { "[mental_simulation] favorable count=#{sims.size}" }
                { simulations: sims.map(&:to_h), count: sims.size }
              end

              def failed_simulations_report(**)
                sims = engine.failed_simulations
                log.debug { "[mental_simulation] failed count=#{sims.size}" }
                { simulations: sims.map(&:to_h), count: sims.size }
              end

              def riskiest_simulations_report(limit: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:report_limit], **)
                sims = engine.riskiest_simulations(limit: limit)
                log.debug { "[mental_simulation] riskiest count=#{sims.size} limit=#{limit}" }
                { simulations: sims.map(&:to_h), count: sims.size }
              end

              def prune_completed(**)
                pruned = engine.prune_simulations
                log.debug { "[mental_simulation] pruned #{pruned} completed simulations" }
                { success: true, pruned: pruned }
              end

              def mental_simulation_stats(**)
                stats = engine.to_h.except(:simulations)
                log.debug { "[mental_simulation] stats total=#{stats[:total_simulations]}" }
                stats
              end

              private

              def engine(**)
                @engine || ENGINE_INIT_LOCK.synchronize do
                  @engine ||= Legion::Extensions::Agentic::Imagination::MentalSimulation::Helpers::SimulationEngine.new
                end
              end
            end
          end
        end
      end
    end
  end
end
