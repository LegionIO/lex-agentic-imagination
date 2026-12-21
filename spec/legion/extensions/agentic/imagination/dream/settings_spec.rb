# frozen_string_literal: true

require 'tmpdir'

RSpec.describe Legion::Extensions::Agentic::Imagination do
  let(:client) { Legion::Extensions::Agentic::Imagination::Dream::Client.new }

  it 'registers Dream defaults alongside other agentic extensions before host discovery' do
    expect(described_class.settings[:dream]).to eq(described_class.default_settings[:dream])
    expect(Legion::Settings[:extensions][:agentic][:memory]).to have_key(:trace)
    expect(described_class.settings[:dream]).not_to have_key(:dream)
  end

  it 'applies request-scoped limits to both the runner and its store without caching a previous profile' do
    traces = Array.new(4) { |i| { trace_id: i, emotional_intensity: 0.5 } }
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { agenda_max_items: 2 } } } }) do
      expect(client.phase_agenda_formation(data: { unresolved_traces: traces })).to eq(agenda_items: 2)
      client.dream_store.add_agenda_item(type: :curious, content: {}, weight: 0.8)
      expect(client.dream_store.agenda.size).to eq(2)
      expect(described_class.settings[:dream][:partition_ttl]).to eq(604_800)
    end
    client.dream_store.clear
    expect(client.phase_agenda_formation(data: { unresolved_traces: traces })).to eq(agenda_items: 4)
  end

  it 'respects explicit zero limits and a disabled journal before doing any provider work' do
    overrides = { agenda_max_items: 0, association_walk_hops: 0, journal_enabled: false }
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: overrides } } }) do
      expect(Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer).not_to receive(:synthesize_agenda)
      expect(Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer).not_to receive(:narrate_journal)
      expect(client.phase_agenda_formation).to eq(agenda_items: 0)
      expect(Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker.walk(store: nil, start_id: 'unused')).to eq([])
      expect(Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.write_entry(results: {}, phase_data: {})).to be_nil
    end
  end

  it 'writes the journal to the current profile directory with the retained agenda' do
    Dir.mktmpdir do |dir|
      Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { journal_directory: dir } } } }) do
        snapshot = [{ type: :architectural_gap, content: { gap_name: :memory }, weight: 0.4 }]
        path = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.write_entry(
          results: { agenda_formation: { agenda_items: 1 } }, phase_data: { agenda_snapshot: snapshot }
        )
        expect(File.dirname(path)).to eq(dir)
        expect(File.read(path)).to include('architectural_gap', 'gap_name=memory')
      end
    end
  end
end
