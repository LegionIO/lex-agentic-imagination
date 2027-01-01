# frozen_string_literal: true

require 'legion/extensions/actors/every'
require 'legion/extensions/agentic/imagination/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module MentalSimulation
          module Actor
            class Maintenance < Legion::Extensions::Actors::Every
              # Prune only the simulations owned by this process.
              use_runner false
              check_subtask false

              def time(**)
                seconds = Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:maintenance_interval]
                return seconds if seconds.is_a?(Numeric) && seconds.real? && seconds.finite? && seconds.positive?

                raise ArgumentError, 'mental_simulation.maintenance_interval must be a positive finite number of seconds'
              end

              def runner_class = Legion::Extensions::Agentic::Imagination::MentalSimulation::Runners::MentalSimulation

              def runner_function
                log.debug { 'action=select_job function=prune_completed' }
                'prune_completed'
              end
            end
          end
        end
      end
    end
  end
end
