# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Aurora
          module Actor
            class Decay < Legion::Extensions::Actors::Every
              def runner_class = Runners::CognitiveAurora

              def runner_function
                log.debug { 'action=select_job function=fade_all' }
                'fade_all'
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
