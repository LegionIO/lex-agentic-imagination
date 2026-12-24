# frozen_string_literal: true

require 'legion/extensions/agentic/imagination/version'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/lucidity'
require 'legion/extensions/agentic/imagination/origami'
require 'legion/extensions/agentic/imagination/alchemy'
require 'legion/extensions/agentic/imagination/genesis'
require 'legion/extensions/agentic/imagination/greenhouse'
require 'legion/extensions/agentic/imagination/garden'
require 'legion/extensions/agentic/imagination/aurora'
require 'legion/extensions/agentic/imagination/volcano'
require 'legion/extensions/agentic/imagination/liminal'
require 'legion/extensions/agentic/imagination/constellation'
require 'legion/extensions/agentic/imagination/creativity'
require 'legion/extensions/agentic/imagination/dream'
require 'legion/extensions/agentic/imagination/imagery'
require 'legion/extensions/agentic/imagination/mental_simulation'
require 'legion/extensions/agentic/imagination/time_travel'
require 'legion/extensions/agentic/imagination/prospection'
require 'legion/extensions/agentic/imagination/embodied_simulation'

module Legion
  module Extensions
    module Agentic
      module Imagination
        extend Legion::Extensions::Core if Legion::Extensions.const_defined? :Core, false

        def self.remote_invocable?(**)
          false
        end

        def self.mcp_tools?(**)
          false
        end
      end
    end
  end
end
