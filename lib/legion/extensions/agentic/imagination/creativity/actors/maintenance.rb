# frozen_string_literal: true

require 'legion/extensions/actors/every'
require 'legion/extensions/agentic/imagination/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Creativity
          module Actor
            class Maintenance < Legion::Extensions::Actors::Every
              def runner_class = Legion::Extensions::Agentic::Imagination::Creativity::Runners::Creativity

              def runner_function
                log.debug { 'action=select_job function=creative_tick' }
                'creative_tick'
              end

              def time(**)
                seconds = Legion::Extensions::Agentic::Imagination.settings[:creativity][:maintenance_interval]
                return seconds if seconds.is_a?(Numeric) && seconds.real? && seconds.finite? && seconds.positive?

                raise ArgumentError, 'creativity.maintenance_interval must be a positive finite number of seconds'
              end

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
