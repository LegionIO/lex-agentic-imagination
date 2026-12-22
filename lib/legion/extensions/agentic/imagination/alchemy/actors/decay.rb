# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Alchemy
          module Actor
            class Decay < Legion::Extensions::Actors::Every
              def runner_class = Runners::CognitiveAlchemy

              def runner_function
                log.debug { 'action=select_job function=decay_all' }
                'decay_all'
              end

              def time = 120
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
