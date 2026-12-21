# frozen_string_literal: true

require 'legion/extensions/agentic/imagination/mental_simulation/runners/mental_simulation'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module MentalSimulation
          class Client
            include Legion::Extensions::Agentic::Imagination::MentalSimulation::Runners::MentalSimulation

            def initialize(**)
              @engine = Legion::Extensions::Agentic::Imagination::MentalSimulation::Helpers::SimulationEngine.new
            end

            private

            attr_reader :engine
          end
        end
      end
    end
  end
end
