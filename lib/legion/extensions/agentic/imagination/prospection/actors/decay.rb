# frozen_string_literal: true

require 'legion/extensions/actors/every'
require 'legion/extensions/agentic/imagination/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Prospection
          module Actor
            class Decay < Legion::Extensions::Actors::Every
              # Maintain process-local state without creating tasks or downstream work.
              use_runner false
              check_subtask false
              generate_task false
              run_now false

              def runner_class
                Legion::Extensions::Agentic::Imagination::Prospection::Runners::Prospection
              end

              def runner_function
                log.debug { 'action=select_job function=update_prospection' }
                'update_prospection'
              end

              def time(**)
                seconds = Legion::Extensions::Agentic::Imagination.settings[:prospection][:decay_interval]
                return seconds if seconds.is_a?(Numeric) && seconds.real? && seconds.finite? && seconds.positive?

                raise ArgumentError, 'prospection.decay_interval must be a positive finite number of seconds'
              end
            end
          end
        end
      end
    end
  end
end
