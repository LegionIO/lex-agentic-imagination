# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module EmbodiedSimulation
          module Actor
            class Maintenance < Legion::Extensions::Actors::Every
              def runner_class = Runners::EmbodiedSimulation

              def runner_function
                log.debug { 'action=select_job function=update_embodied_simulation' }
                'update_embodied_simulation'
              end

              def time = 60
              def use_runner? = false
              def check_subtask? = false
              def generate_task? = false
            end
          end
        end
      end
    end
  end
end
