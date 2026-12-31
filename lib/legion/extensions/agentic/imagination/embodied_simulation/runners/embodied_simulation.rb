# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/embodied_simulation/helpers/simulation_context'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module EmbodiedSimulation
          module Runners
            module EmbodiedSimulation
              include Legion::Logging::Helper

              extend self

              include Legion::Extensions::Agentic::Imagination::EmbodiedSimulation::Helpers::SimulationContext
              include Legion::Extensions::Agentic::Imagination::EmbodiedSimulation::Helpers::Constants

              include Legion::Extensions::Helpers::Lex if defined?(Legion::Extensions::Helpers::Lex)

              def create_simulation(simulation_type:, domain:, initial_state: {},
                                    fidelity: Legion::Extensions::Agentic::Imagination::EmbodiedSimulation::Helpers::Constants::DEFAULT_FIDELITY, **)
                sim = engine.create_simulation(
                  simulation_type: simulation_type, domain: domain,
                  initial_state: initial_state, fidelity: fidelity
                )
                unless sim
                  log.info { 'action=create_simulation status=skipped reason=limit_or_invalid_type' }
                  return { success: false, reason: :limit_or_invalid_type }
                end

                log.info { 'action=create_simulation status=completed' }
                { success: true, simulation_id: sim.id, simulation_type: sim.simulation_type, domain: sim.domain }
              end

              def add_simulation_step(sim_id:, action:, expected_state: {}, confidence: Legion::Extensions::Agentic::Imagination::EmbodiedSimulation::Helpers::Constants::DEFAULT_FIDELITY,
                                      somatic_signal: 0.0, **)
                step = engine.add_step(
                  sim_id: sim_id, action: action, expected_state: expected_state,
                  confidence: confidence, somatic_signal: somatic_signal
                )
                unless step
                  log.info { 'action=add_simulation_step status=skipped reason=not_found_or_full' }
                  return { success: false, reason: :not_found_or_full }
                end

                log.info { "action=add_simulation_step index=#{step.index}" }
                { success: true, step_index: step.index, action: step.action }
              end

              def complete_simulation(sim_id:, valence:, **)
                result = engine.complete_simulation(sim_id: sim_id, valence: valence)
                unless result
                  log.info { 'action=complete_simulation status=skipped reason=not_found_or_invalid' }
                  return { success: false, reason: :not_found_or_invalid }
                end

                log.info { 'action=complete_simulation status=completed' }
                { success: true, simulation_id: sim_id, valence: valence }
              end

              def rehearse_action(domain:, action_sequence:, initial_state: {}, **)
                sim = engine.rehearse(domain: domain, action_sequence: action_sequence, initial_state: initial_state)
                unless sim
                  log.info { 'action=rehearse_action status=skipped reason=limit_reached' }
                  return { success: false, reason: :limit_reached }
                end

                log.info { "action=rehearse_action steps=#{sim.step_count}" }
                { success: true, simulation_id: sim.id, step_count: sim.step_count,
                  somatic_avg: sim.aggregate_somatic.round(4) }
              end

              def run_counterfactual(domain:, actual_outcome:, alternative_actions:, initial_state: {}, **)
                sim = engine.counterfactual(
                  domain: domain, actual_outcome: actual_outcome,
                  alternative_actions: alternative_actions, initial_state: initial_state
                )
                unless sim
                  log.info { 'action=run_counterfactual status=skipped reason=limit_reached' }
                  return { success: false, reason: :limit_reached }
                end

                log.info { "action=run_counterfactual steps=#{sim.step_count}" }
                { success: true, simulation_id: sim.id, step_count: sim.step_count }
              end

              def evaluate_simulation(sim_id:, **)
                result = engine.evaluate_simulation(sim_id: sim_id)
                unless result
                  log.debug { 'action=evaluate_simulation status=skipped reason=not_found' }
                  return { success: false, reason: :not_found }
                end

                log.debug { 'action=evaluate_simulation status=completed' }
                { success: true }.merge(result)
              end

              def compare_simulations(sim_ids:, **)
                ranked = engine.compare_simulations(*sim_ids)
                log.debug { "action=compare_simulations count=#{ranked.size}" }
                { success: true, ranked: ranked, count: ranked.size }
              end

              def calibrate_simulation(sim_id:, actual_valence:, **)
                label = engine.calibrate(sim_id: sim_id, actual_valence: actual_valence)
                unless label
                  log.info { 'action=calibrate_simulation status=skipped reason=not_found_or_incomplete' }
                  return { success: false, reason: :not_found_or_incomplete }
                end

                log.info { "action=calibrate_simulation calibration=#{engine.calibration.round(4)}" }
                { success: true, calibration: engine.calibration.round(4), fidelity_label: label }
              end

              def update_embodied_simulation(**)
                engine.decay_all
                log.info { 'action=update_embodied_simulation status=completed' }
                { success: true }.merge(engine.to_h)
              end

              def embodied_simulation_stats(**)
                log.debug { 'action=embodied_simulation_stats status=completed' }
                { success: true }.merge(engine.to_h)
              end
            end
          end
        end
      end
    end
  end
end
