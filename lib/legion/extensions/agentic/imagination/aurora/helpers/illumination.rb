# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Aurora
          module Helpers
            module Illumination
              include Legion::Logging::Helper

              def default_engine
                @default_engine ||= Legion::Extensions::Agentic::Imagination::Aurora::Helpers::AuroraEngine.new
              end
            end
          end
        end
      end
    end
  end
end
