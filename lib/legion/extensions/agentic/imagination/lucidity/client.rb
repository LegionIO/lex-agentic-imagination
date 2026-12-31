# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Lucidity
          class Client
            include Legion::Extensions::Agentic::Imagination::Lucidity::Runners::CognitiveLucidity

            attr_reader :engine, :default_engine

            def initialize(engine: nil, **)
              @default_engine = engine || Legion::Extensions::Agentic::Imagination::Lucidity::Helpers::LucidityEngine.new
              @engine = @default_engine
            end
          end
        end
      end
    end
  end
end
