# frozen_string_literal: true

require 'securerandom'
require 'legion/extensions/agentic/imagination/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module MentalSimulation
          module Helpers
            class SimulationStep
              attr_reader :id, :action, :predicted_outcome, :confidence, :risk,
                          :preconditions, :postconditions, :created_at

              def initialize(action:, predicted_outcome: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:default_predicted_outcome],
                             confidence: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:default_confidence],
                             risk: Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:default_risk],
                             preconditions: [], postconditions: [], **)
                @id               = SecureRandom.uuid
                @action           = action
                @predicted_outcome = predicted_outcome.to_sym
                @confidence       = confidence.clamp(0.0, 1.0)
                @risk             = risk.clamp(0.0, 1.0)
                @preconditions    = Array(preconditions)
                @postconditions   = Array(postconditions)
                @created_at       = Time.now.utc
              end

              def favorable?(**)
                %i[success partial_success].include?(@predicted_outcome) && @confidence >= Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:min_confidence]
              end

              def risky?(**)
                @risk >= Legion::Extensions::Agentic::Imagination.settings[:mental_simulation][:risk_threshold]
              end

              def to_h(**)
                {
                  id:                @id,
                  action:            @action,
                  predicted_outcome: @predicted_outcome,
                  confidence:        @confidence,
                  risk:              @risk,
                  preconditions:     @preconditions,
                  postconditions:    @postconditions,
                  created_at:        @created_at
                }
              end
            end
          end
        end
      end
    end
  end
end
