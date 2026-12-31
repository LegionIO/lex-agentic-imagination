# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Prospection
          module Helpers
            module Forecasting
              include Legion::Logging::Helper

              def prospection_engine
                @prospection_engine ||= Legion::Extensions::Agentic::Imagination::Prospection::Helpers::ProspectionEngine.new
              end
            end
          end
        end
      end
    end
  end
end
