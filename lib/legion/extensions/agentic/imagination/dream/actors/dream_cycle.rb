# frozen_string_literal: true

require 'legion/extensions/actors/every'
require 'legion/extensions/agentic/imagination/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Actor
            class DreamCycle < Legion::Extensions::Actors::Every
              generate_task true
              check_subtask false

              def time(**) = Legion::Extensions::Agentic::Imagination.settings[:dream][:cycle_interval]

              def function
                log.debug { 'action=select_job function=execute_dream_cycle' }
                :execute_dream_cycle
              end
            end
          end
        end
      end
    end
  end
end
