# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module EmbodiedSimulation
          module Helpers
            module SimulationContext
              include Legion::Logging::Helper

              def engine
                @engine ||= Legion::Extensions::Agentic::Imagination::EmbodiedSimulation::Helpers::SimulationEngine.new
              end
            end
          end
        end
      end
    end
  end
end
