# frozen_string_literal: true

require 'legion/extensions/actors/every'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Actor
            class DreamCycle < Legion::Extensions::Actors::Every
              # This local cycle owns memory consolidation and its journal.
              time 300
              use_runner false
              check_subtask false

              def runner_function = 'execute_dream_cycle'
            end
          end
        end
      end
    end
  end
end
