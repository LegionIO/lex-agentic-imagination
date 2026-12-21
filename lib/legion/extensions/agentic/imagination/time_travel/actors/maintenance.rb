# frozen_string_literal: true

require 'legion/extensions/actors/every'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module TimeTravel
          module Actor
            class Maintenance < Legion::Extensions::Actors::Every
              # Decay belongs to the process that holds the journeys.
              time 60
              use_runner false
              check_subtask false

              def runner_class = Legion::Extensions::Agentic::Imagination::TimeTravel::Runners::MentalTimeTravel
              def runner_function = 'update_mental_time_travel'
            end
          end
        end
      end
    end
  end
end
