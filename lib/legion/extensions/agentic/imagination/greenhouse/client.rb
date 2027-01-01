# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Greenhouse
          class Client
            include Legion::Extensions::Agentic::Imagination::Greenhouse::Runners::CognitiveGreenhouse

            def initialize(greenhouse: nil, **)
              @greenhouse      = greenhouse || Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Greenhouse.new
              @default_engine  = Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::GreenhouseEngine.new(greenhouse: @greenhouse)
            end

            attr_reader :greenhouse
          end
        end
      end
    end
  end
end
