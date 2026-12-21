# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module MentalSimulation
          module Helpers
            module Constants
              SIMULATION_STATES = %i[pending running completed failed aborted].freeze
              STEP_OUTCOMES     = %i[success partial_success failure unknown].freeze

              CONFIDENCE_LABELS = {
                (0.8..)     => :very_confident,
                (0.6...0.8) => :confident,
                (0.4...0.6) => :uncertain,
                (0.2...0.4) => :doubtful,
                (..0.2)     => :very_doubtful
              }.freeze

              RISK_LABELS = {
                (0.8..)     => :critical,
                (0.6...0.8) => :high,
                (0.4...0.6) => :moderate,
                (0.2...0.4) => :low,
                (..0.2)     => :negligible
              }.freeze
            end
          end
        end
      end
    end
  end
end
