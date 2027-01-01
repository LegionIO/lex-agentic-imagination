# frozen_string_literal: true

source 'https://rubygems.org'

gemspec

# Compile against the preview ABI instead of loading the precompiled SQLite extension.
gem 'sqlite3', force_ruby_platform: RUBY_VERSION.start_with?('4.1.') && RUBY_PATCHLEVEL.negative?

# Native persistence fixtures use the published current-store model binding.
gem 'legion-data', '>= 1.11.26'

# PR checks stage the same companion gems at pinned revisions.
companions = File.expand_path('.ci-dependencies', __dir__)
%w[
  ../../legion-llm ../../legion-mcp ../../extensions-ai/lex-llm
  ../lex-agentic-memory ../lex-agentic-language ../lex-agentic-defense ../../extensions/lex-privatecore
].each do |sibling|
  name = File.basename(sibling)
  path = File.directory?(companions) ? File.join(companions, name) : File.expand_path(sibling, __dir__)
  gem name, path: path, require: false if File.directory?(path) && File.file?(File.join(path, "#{name}.gemspec"))
end

gem 'rubocop-legion'
