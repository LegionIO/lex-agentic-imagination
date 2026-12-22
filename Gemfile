# frozen_string_literal: true

source 'https://rubygems.org'

gemspec

# PR checks stage Memory until its public trace API is released.
memory_path = File.expand_path('.ci-dependencies/lex-agentic-memory', __dir__)
gem 'lex-agentic-memory', path: memory_path, require: false if File.file?(File.join(memory_path, 'lex-agentic-memory.gemspec')) && File.directory?(memory_path)

gem 'rubocop-legion'
