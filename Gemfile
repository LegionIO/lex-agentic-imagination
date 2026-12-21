# frozen_string_literal: true

source 'https://rubygems.org'

gemspec

# PR checks stage Memory's public trace API and its matching Data models.
%w[legion-data lex-agentic-memory].each do |name|
  path = File.expand_path(".ci-dependencies/#{name}", __dir__)
  gem name, path: path, require: false if File.directory?(path) && File.file?(File.join(path, "#{name}.gemspec"))
end

gem 'rubocop-legion'
