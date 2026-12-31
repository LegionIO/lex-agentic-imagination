# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module MentalSimulation
          module Helpers
            module SimulationLifecycle
              include Legion::Logging::Helper

              @engine_init_lock = Mutex.new

              class << self
                attr_reader :engine_init_lock
              end

              def engine(**)
                @engine || Legion::Extensions::Agentic::Imagination::MentalSimulation::Helpers::SimulationLifecycle.engine_init_lock.synchronize do
                  @engine ||= Legion::Extensions::Agentic::Imagination::MentalSimulation::Helpers::SimulationEngine.new
                end
              end
            end
          end
        end
      end
    end
  end
end
