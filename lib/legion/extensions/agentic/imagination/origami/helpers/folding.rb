# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Origami
          module Helpers
            module Folding
              include Legion::Logging::Helper

              def default_engine
                @default_engine ||= Legion::Extensions::Agentic::Imagination::Origami::Helpers::OrigamiEngine.new
              end
            end
          end
        end
      end
    end
  end
end
