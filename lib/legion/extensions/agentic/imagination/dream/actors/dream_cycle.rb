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
              # This local cycle owns memory consolidation and its journal.
              use_runner false
              check_subtask false

              def time(**) = Legion::Extensions::Agentic::Imagination.settings[:dream][:cycle_interval]

              def runner_function = 'execute_dream_cycle'
            end
          end
        end
      end
    end
  end
end
