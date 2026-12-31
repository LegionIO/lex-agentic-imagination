# frozen_string_literal: true

require 'legion/extensions/actors/every'
require 'legion/extensions/agentic/imagination/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Greenhouse
          module Actor
            class Maintenance < Legion::Extensions::Actors::Every
              # Maintain process-local state without creating tasks or downstream work.
              use_runner false
              check_subtask false
              generate_task false

              def runner_class = Legion::Extensions::Agentic::Imagination::Greenhouse::Runners::CognitiveGreenhouse

              def runner_function
                log.debug { 'action=select_job function=tend_greenhouse' }
                'tend_greenhouse'
              end

              def time(**)
                seconds = Legion::Extensions::Agentic::Imagination.settings[:greenhouse][:maintenance_interval]
                return seconds if seconds.is_a?(Numeric) && seconds.real? && seconds.finite? && seconds.positive?

                raise ArgumentError, 'greenhouse.maintenance_interval must be a positive finite number of seconds'
              end
            end
          end
        end
      end
    end
  end
end
