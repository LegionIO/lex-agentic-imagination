# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Liminal
          module Helpers
            module CrossingLifecycle
              def default_engine
                @default_engine ||= Legion::Extensions::Agentic::Imagination::Liminal::Helpers::LiminalEngine.new
              end
            end
          end
        end
      end
    end
  end
end
