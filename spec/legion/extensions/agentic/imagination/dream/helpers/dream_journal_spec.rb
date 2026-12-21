# frozen_string_literal: true

require 'tmpdir'

RSpec.describe Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal do
  let(:bound) { Module.new }
  let(:partition) { 'instance-a' }

  around do |example|
    Dir.mktmpdir('dream-scopes') do |directory|
      settings = { journal_directory: directory, context: { selection_window: 2, history_limit: 2 } }
      Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: settings } } }) { example.run }
    end
  end

  before do
    stub_const('Legion::Identity::Process', bound)
    stub_const('Legion::Mode', Module.new)
    allow(bound).to receive(:resolved?).and_return(true)
    enhancer = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer
    allow(enhancer).to receive(:available?).and_return(true)
    allow(enhancer).to receive(:narrate_journal) { |phase_data:, **| phase_data.fetch(:fixture) }
  end

  def journal(name:, part: partition, write: nil, **)
    Legion::Settings.with_overlay(client: { name: name }) do
      key = described_class.scope(partition: part)
      if write
        described_class.write_entry(results: {}, phase_data: { journal_scope: key, fixture: write })
      else
        described_class.recent(scope: key, partition: part).map { |row| row[:narrative] }
      end
    end
  end

  it 'reads the most recent entries across agent and infra for a verified process only' do
    journal(name: 'agent.sam.node-a', write: 'Oldest')
    journal(name: 'infra.sam.node-a', write: 'Middle')
    journal(name: 'agent.sam.node-a', write: 'Newest')
    journal(name: 'agent.pat.node-a', write: 'Different owner')
    journal(name: 'agent.sam.node-b', write: 'Different host')
    journal(name: 'agent.sam.node-a', part: 'instance-b', write: 'Different partition')
    %i[agent infra].each do |mode|
      name = "#{mode}.sam.node-a"
      allow(bound).to receive_messages(queue_prefix: name, mode: mode)
      expect(journal(name: name)).to eq(%w[Middle Newest])
    end
  end

  it 'keeps unresolved, non-host, mismatched, worker and lite scopes isolated' do
    journal(name: 'agent.sam.node-a', write: 'Public dream')
    allow(bound).to receive_messages(queue_prefix: 'infra.sam.node-a', mode: :infra, resolved?: false)
    expect(journal(name: 'infra.sam.node-a')).to be_empty
    allow(bound).to receive_messages(queue_prefix: 'infra.pat.node-a', resolved?: true)
    expect(journal(name: 'infra.sam.node-a')).to be_empty
    %i[worker lite].each do |mode|
      name = "#{mode}.sam.node-a"
      allow(bound).to receive_messages(queue_prefix: name, mode: mode)
      expect(journal(name: name)).to be_empty
    end
    hide_const('Legion::Identity::Process')
    expect(journal(name: 'infra.sam.node-a')).to be_empty
    expect(journal(name: 'agent.sam.node-a')).to eq(['Public dream'])
  end
end
