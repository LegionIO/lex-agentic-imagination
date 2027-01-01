# frozen_string_literal: true

require 'bundler/setup'
require 'tmpdir'
require 'legion/logging'
require 'legion/settings'
require 'legion/cache/helper'
require 'legion/crypt/helper'
require 'legion/data/helper'
require 'legion/json/helper'
require 'legion/transport/helper'

module Legion
  module Extensions
    module Core
      def self.extended(_base); end
    end

    module Helpers
      module Lex
        include Legion::Logging::Helper
        include Legion::Settings::Helper
        include Legion::Cache::Helper
        include Legion::Crypt::Helper
        include Legion::Data::Helper
        include Legion::JSON::Helper
        include Legion::Transport::Helper
      end
    end

    module Actors
      class Every
        include Legion::Extensions::Helpers::Lex

        def self.use_runner(value)
          define_method(:use_runner?) { value }
        end

        def self.check_subtask(value)
          define_method(:check_subtask?) { value }
        end

        def self.generate_task(value)
          define_method(:generate_task?) { value }
        end

        def self.run_now(value)
          define_method(:run_now?) { value }
        end

        def use_runner? = true
        def generate_task? = false
        def run_now? = false

        def runner_class
          Object.const_get(self.class.name.sub('::Actor::', '::Runners::'), false)
        end
      end

      class Once
        include Legion::Extensions::Helpers::Lex
      end
    end
  end
end

$LOADED_FEATURES << 'legion/extensions/actors/every'
$LOADED_FEATURES << 'legion/extensions/actors/once'

require 'legion/extensions/agentic/memory/trace'
require 'legion/extensions/agentic/memory/trace/client'
require 'legion/extensions/agentic/self/identity/client'
require 'legion/extensions/agentic/affect/emotion/client'
require 'legion/extensions/tick'
require 'legion/extensions/tick/client'
require 'legion/extensions/agentic/imagination'

RSpec.configure do |config|
  config.around(:example, :isolated_dream_journal) do |example|
    Dir.mktmpdir('dream') do |dir|
      Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { journal_directory: dir } } } }) { example.run }
    end
  end
  config.example_status_persistence_file_path = '.rspec_status'
  config.disable_monkey_patching!
  config.expect_with(:rspec) { |c| c.syntax = :expect }
end
