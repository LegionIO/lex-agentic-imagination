# frozen_string_literal: true

require 'legion/extensions/actors/every'
require 'legion/extensions/agentic/imagination/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module TimeTravel
          module Actor
            class Maintenance < Legion::Extensions::Actors::Every
              # Decay belongs to the process that holds the journeys.
              use_runner false
              check_subtask false

              def time(**) = Legion::Extensions::Agentic::Imagination.settings[:time_travel][:maintenance_interval]

              def runner_class = Legion::Extensions::Agentic::Imagination::TimeTravel::Runners::MentalTimeTravel

              def runner_function
                log.debug { 'action=select_job function=update_mental_time_travel' }
                'update_mental_time_travel'
              end
            end
          end
        end
      end
    end
  end
end
