# frozen_string_literal: true

require 'tmpdir'
require 'legion/extensions/agentic/imagination/dream/actors/dream_cycle'

RSpec.describe Legion::Extensions::Agentic::Imagination do
  let(:client) { Legion::Extensions::Agentic::Imagination::Dream::Client.new }
  let(:store) { Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new }
  let(:trace) { Legion::Extensions::Agentic::Memory::Trace::Helpers::Trace }

  it 'reads the dream timer interval when the actor starts' do
    actor = Legion::Extensions::Agentic::Imagination::Dream::Actor::DreamCycle.new
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { cycle_interval: 90 } } } }) do
      expect(actor.time).to eq(90)
    end
    expect(actor.time).to eq(300)
  end

  it 'uses Memory’s starting strength alongside the Dream consolidation threshold' do
    item = trace.new_trace(type: :episodic, content_payload: {}).merge(strength: 0.4, peak_strength: 0.4, reinforcement_count: 2)
    store.write_trace(trace: item)
    overrides = {
      memory:      { trace: { starting_strengths: { episodic: 0.3 } } },
      imagination: { dream: { consolidation_candidate_threshold: 2 } }
    }
    Legion::Settings.with_overlay(extensions: { agentic: overrides }) do
      expect(client.phase_memory_audit(store: store)[:consolidation_candidates]).to eq(0)
    end
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: overrides[:imagination] } }) do
      expect(client.phase_memory_audit(store: store)[:consolidation_candidates]).to eq(1)
    end
  end

  it 'uses matching unresolved thresholds for the audit and walk selection' do
    item = trace.new_trace(type: :episodic, content_payload: {}, emotional_intensity: 0.3)
    store.write_trace(trace: item)
    expect(client.phase_memory_audit(store: store)[:unresolved_count]).to eq(0)
    overrides = { unresolved: { episodic_intensity: 0.25 } }
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: overrides } } }) do
      expect(client.phase_memory_audit(store: store)[:unresolved_count]).to eq(1)
      expect(client.phase_association_walk(store: store)[:start_trace]).to eq(item[:trace_id])
    end
  end

  it 'uses the selected recency weight, strength change and unresolvable agenda weight' do
    first = trace.new_trace(type: :trust, content_payload: {}, emotional_intensity: 0.1)
    last = trace.new_trace(type: :trust, content_payload: {}, emotional_intensity: 0.9)
    last[:last_reinforced] -= 1000
    store.write_trace(trace: first)
    store.write_trace(trace: last)
    overrides = { contradiction_recency_weights: { recency_weighted: 0 }, contradiction_strength_change: 0, surfacing_weight: 0 }
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: overrides } } }) do
      result = Legion::Extensions::Agentic::Imagination::Dream::Helpers::ContradictionDetector.resolve(
        trace_ids: [first[:trace_id], last[:trace_id]], store: store
      )
      expect(result[:winner_id]).to eq(last[:trace_id])
      expect(store.trace(trace_id: last[:trace_id])[:strength]).to eq(last[:strength])
      client.phase_agenda_formation(data: { contradictions: [{ resolution: :unresolvable }] })
      expect(client.dream_store.agenda.first[:weight]).to eq(0)
    end
  end

  it 'uses the configured association depth weight and Apollo promotion threshold' do
    first = trace.new_trace(type: :episodic, content_payload: 'first')
    last = trace.new_trace(type: :semantic, content_payload: 'last')
    first[:associated_traces] << last[:trace_id]
    store.write_trace(trace: first)
    store.write_trace(trace: last)
    knowledge = Module.new
    stub_const('Legion::Extensions::Apollo::Runners::Knowledge', knowledge)
    expect(knowledge).to receive(:handle_ingest).once.and_return(success: true, entry_id: 1)
    overrides = { association_depth_weight: 0, promotion_novelty_threshold: 1 }
    data = {}
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: overrides } } }) do
      data[:walk_results] = Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker.walk(store: store, start_id: first[:trace_id])
      expect(data[:walk_results].first[:novelty_score]).to eq(1)
      expect(client.phase_knowledge_promotion(data: data, store: store)).to eq(promoted: 0)
    end
    expect(client.phase_knowledge_promotion(data: data, store: store)).to eq(promoted: 1)
  end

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
