# frozen_string_literal: true

require 'legion/extensions/actors/every'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module MentalSimulation
          module Actor
            class Maintenance < Legion::Extensions::Actors::Every
              # Prune only the simulations owned by this process.
              time 300
              use_runner false
              check_subtask false

              def runner_class = Legion::Extensions::Agentic::Imagination::MentalSimulation::Runners::MentalSimulation
              def runner_function = 'prune_completed'
            end
          end
        end
      end
    end
  end
end
