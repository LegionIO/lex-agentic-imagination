# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Alchemy
          module Helpers
            module SubstanceCatalog
              include Legion::Logging::Helper

              def filter_substances(substances, stage:, element_type:, **)
                r = substances
                r = r.select { |s| s.stage == stage.to_sym } if stage
                r = r.select { |s| s.element_type == element_type.to_sym } if element_type
                r
              end

              def resolve_engine(engine)
                engine || default_engine
              end

              def default_engine
                @default_engine ||= Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::AlchemyEngine.new
              end
            end
          end
        end
      end
    end
  end
end
