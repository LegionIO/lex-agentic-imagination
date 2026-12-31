# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Garden
          module Helpers
            module Cultivation
              include Legion::Logging::Helper

              def resolve_engine(engine)
                engine || default_engine
              end

              def default_engine
                @default_engine ||= Legion::Extensions::Agentic::Imagination::Garden::Helpers::GardenEngine.new
              end
            end
          end
        end
      end
    end
  end
end
