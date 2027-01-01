# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Liminal
          class Client
            include Legion::Extensions::Agentic::Imagination::Liminal::Runners::CognitiveLiminal

            def initialize(**)
              @default_engine = Legion::Extensions::Agentic::Imagination::Liminal::Helpers::LiminalEngine.new
            end
          end
        end
      end
    end
  end
end
