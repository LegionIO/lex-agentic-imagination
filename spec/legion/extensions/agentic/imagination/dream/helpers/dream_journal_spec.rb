# frozen_string_literal: true

require 'fileutils'
require 'tmpdir'

RSpec.describe Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal do
  let(:bound) { Module.new }
  let(:partition) { 'instance-a' }

  around do |example|
    FileUtils.mkdir_p('tmp')
    Dir.mktmpdir('dream-scopes', 'tmp') do |directory|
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

  it 'applies the pending limit to usable reflections in checkpoint order and leaves later files unread' do
    scope = described_class.scope(partition: partition)
    paths = ['first', nil, '  ', 'second', 'third'].map do |text|
      described_class.write_entry(results: {}, phase_data: { journal_scope: scope, journal_narrative: text })
    end
    cursor = described_class.pending(scope: scope, cursor: nil, limit: 1).first.first
    allow(File).to receive(:open).and_call_original
    expect(File).not_to receive(:open).with(paths.first, File::RDONLY | File::NOFOLLOW)
    expect(File).not_to receive(:open).with(paths.last, File::RDONLY | File::NOFOLLOW)
    expect(described_class.pending(scope: scope, cursor: cursor, limit: 1).map(&:last)).to eq(['second'])
  end

  it 'resumes in digest order when several journal names share the same microsecond' do
    scope = described_class.scope(partition: partition)
    directory = Legion::Extensions::Agentic::Imagination.settings[:dream][:journal_directory]
    names = Array.new(5) { |i| "dream-2026-12-21_152400_00012300#{i}-#{scope}.md" }
    names.each do |name|
      content = described_class.build_entry(results: {}, phase_data: { journal_narrative: name })
      File.write(File.join(directory, name), content)
    end
    ordered = names.sort_by { |name| Digest::SHA256.hexdigest(name) }
    first = described_class.pending(scope: scope, cursor: nil, limit: 2)
    remaining = described_class.pending(scope: scope, cursor: first.last.first, limit: 4)
    expect(first.map(&:last)).to eq(ordered.first(2))
    expect(remaining.map(&:last)).to eq(ordered.drop(2))
  end

  it 'ignores malformed evidence headers and truncated reflections without hiding a later valid journal' do
    scope = described_class.scope(partition: partition)
    signature = Digest::SHA256.hexdigest('observation')
    ['deadbeef', "#{signature},", "\xFF"].each do |header|
      described_class.write_entry(results: {}, phase_data: { journal_scope: scope, signatures: [header], journal_narrative: 'invalid' })
    end
    partial = described_class.write_entry(results: {}, phase_data: { journal_scope: scope, journal_narrative: 'partial' })
    File.write(partial, File.read(partial).split("\n\n---").first)
    described_class.write_entry(results: {}, phase_data: { journal_scope: scope, signatures: [signature], journal_narrative: 'valid' })

    expect(described_class.pending(scope: scope, cursor: nil, limit: 2).map(&:last)).to eq(['valid'])
    expect(described_class.recent(scope: scope)).to eq([{ signatures: [signature], narrative: 'valid' }])
  end

  it 'propagates a failed journal read before a later reflection can advance the compaction checkpoint' do
    scope = described_class.scope(partition: partition)
    first = described_class.write_entry(results: {}, phase_data: { journal_scope: scope, journal_narrative: 'first' })
    described_class.write_entry(results: {}, phase_data: { journal_scope: scope, journal_narrative: 'second' })
    error = Errno::EIO.new
    allow(File).to receive(:open).and_call_original
    allow(File).to receive(:open).with(first, File::RDONLY | File::NOFOLLOW).and_raise(error)
    expect { described_class.pending(scope: scope, cursor: nil, limit: 2) }.to(raise_error { |raised| expect(raised).to equal(error) })
    expect(described_class).to receive(:handle_exception).with(error, level: :warn, operation: :read_dream_entry)
    expect(described_class.recent(scope: scope).map { |entry| entry[:narrative] }).to eq(['second'])
  end

  it 'checks older evidence headers without bringing prior prose or another partition into the selection' do
    key = described_class.scope(partition: partition)
    requested = %w[old outside current].map { |text| Digest::SHA256.hexdigest(text) }
    older = described_class.write_entry(results: {}, phase_data: { journal_scope: key, signatures: [requested.first],
                                                                 journal_narrative: 'Do not read this prose.' })
    other = described_class.scope(partition: 'other')
    described_class.write_entry(results: {}, phase_data: { journal_scope: other, signatures: [requested[1]], journal_narrative: nil })
    2.times { described_class.write_entry(results: {}, phase_data: { journal_scope: key, signatures: [requested.last], journal_narrative: nil }) }

    expect(described_class).not_to receive(:read_entry)
    expect(File).to receive(:open).with(older, File::RDONLY | File::NOFOLLOW).once.and_call_original
    projected = described_class.reviewed(scopes: [key], signatures: requested.to_set, since: 0)
    expect(projected.keys).to eq([requested.first])
    expect(described_class.reviewed(scopes: [key], signatures: requested.to_set, since: Time.now.to_f)).to eq({})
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
