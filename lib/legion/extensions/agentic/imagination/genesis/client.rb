# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Genesis
          class Client
            include Legion::Extensions::Agentic::Imagination::Genesis::Runners::Genesis

            attr_reader :engine

            def initialize(engine: nil, **)
              @engine = engine || Legion::Extensions::Agentic::Imagination::Genesis::Helpers::GenesisEngine.new
            end

            def default_engine
              @engine
            end
          end
        end
      end
    end
  end
end
