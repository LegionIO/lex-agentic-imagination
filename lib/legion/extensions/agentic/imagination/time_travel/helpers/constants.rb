# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module TimeTravel
          module Helpers
            module Constants
              JOURNEY_TYPES        = %i[retrospection prospection].freeze
              JOURNEY_STATES       = %i[planning traveling arrived reflecting completed].freeze
              TEMPORAL_PERSPECTIVES = %i[observer field].freeze

              AUTONOETIC_LABELS = {
                (0.8..)     => :vivid_reliving,
                (0.6...0.8) => :clear_recall,
                (0.4...0.6) => :hazy,
                (0.2...0.4) => :fragmentary,
                (..0.2)     => :semantic_only
              }.freeze
            end
          end
        end
      end
    end
  end
end
