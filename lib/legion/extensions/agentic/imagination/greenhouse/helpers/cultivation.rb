# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Greenhouse
          module Helpers
            module Cultivation
              include Legion::Logging::Helper

              def default_engine
                @default_engine ||= Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::GreenhouseEngine.new
              end
            end
          end
        end
      end
    end
  end
end
