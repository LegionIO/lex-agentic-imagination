# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module EmbodiedSimulation
          class Client
            include Legion::Extensions::Agentic::Imagination::EmbodiedSimulation::Runners::EmbodiedSimulation

            def initialize(engine: nil, **)
              @engine = engine || Legion::Extensions::Agentic::Imagination::EmbodiedSimulation::Helpers::SimulationEngine.new
            end
          end
        end
      end
    end
  end
end
