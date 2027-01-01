# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Lucidity
          module Helpers
            module DreamAwareness
              include Legion::Logging::Helper

              def default_engine
                @default_engine ||= Legion::Extensions::Agentic::Imagination::Lucidity::Helpers::LucidityEngine.new
              end
            end
          end
        end
      end
    end
  end
end
