# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Volcano
          module Helpers
            module Eruption
              include Legion::Logging::Helper

              def resolve_engine(engine)
                engine || volcano_engine
              end

              def volcano_engine
                @volcano_engine ||= Legion::Extensions::Agentic::Imagination::Volcano::Helpers::VolcanoEngine.new
              end
            end
          end
        end
      end
    end
  end
end
