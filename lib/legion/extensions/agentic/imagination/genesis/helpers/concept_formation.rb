# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Genesis
          module Helpers
            module ConceptFormation
              include Legion::Logging::Helper

              def default_engine
                @default_engine ||= Legion::Extensions::Agentic::Imagination::Genesis::Helpers::GenesisEngine.new
              end
            end
          end
        end
      end
    end
  end
end
