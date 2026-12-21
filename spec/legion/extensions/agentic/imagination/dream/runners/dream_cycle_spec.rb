# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Imagination::Dream::Runners::DreamCycle, :isolated_dream_journal do
  let(:memory_store)    { Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new }
  let(:memory_client)   { Legion::Extensions::Agentic::Memory::Trace::Client.new(store: memory_store) }
  let(:identity_client) { Legion::Extensions::Agentic::Self::Identity::Client.new }
  let(:emotion_client)  { Legion::Extensions::Agentic::Affect::Emotion::Client.new }
  let(:client) do
    Legion::Extensions::Agentic::Imagination::Dream::Client.new(
      memory:   memory_client,
      identity: identity_client,
      emotion:  emotion_client
    )
  end
  let(:trace_helper) { Legion::Extensions::Agentic::Memory::Trace::Helpers::Trace }

  describe '#execute_dream_cycle' do
    it 'returns a result hash with all nine phases' do
      result = client.execute_dream_cycle
      expect(result[:phases].keys).to contain_exactly(
        :memory_audit, :association_walk, :contradiction_resolution,
        :identity_entropy_check, :agenda_formation, :consolidation_commit,
        :knowledge_promotion, :dream_reflection, :dream_narration
      )
    end

    it 'returns completed status' do
      result = client.execute_dream_cycle
      expect(result).to include(status: :completed, success: true)
    end

    it 'skips a cycle when the optional Memory client is missing' do
      hide_const('Legion::Extensions::Agentic::Memory::Trace::Client')
      expect(described_class.execute_dream_cycle).to include(status: :skipped, reason: :memory_not_available)
    end

    it 'skips personal stores before loading their traces or sending context to the background journal' do
      store = Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new(partition_id: 'fixture', identity: 'owner-a')
      memory = Legion::Extensions::Agentic::Memory::Trace::Client.new(store: store)
      personal = Legion::Extensions::Agentic::Imagination::Dream::Client.new(memory: memory)
      expect(store).not_to receive(:all_traces)
      expect(Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal).not_to receive(:write_entry)
      expect(personal.execute_dream_cycle).to include(status: :skipped, reason: :personal_store)
    end

    it 'reports runtime phase failures and preserves their phase names' do
      error = IOError.new('unavailable')
      allow(client).to receive(:phase_association_walk).and_raise(error)
      expect(client).to receive(:handle_exception).with(error, level: :error, operation: :association_walk)
      result = client.execute_dream_cycle
      expect(result[:success]).to be(false)
      expect(result[:phases][:association_walk]).to eq(error: 'unavailable')
      expect(result[:phases]).to have_key(:consolidation_commit)
    end
  end

  describe '#phase_memory_audit' do
    before do
      3.times { |i| memory_store.write_trace(trace: trace_helper.new_trace(type: :episodic, content_payload: { i: i })) }
    end

    it 'leaves decay and migration to the scheduled Memory actors' do
      expect(memory_client).not_to receive(:decay_cycle)
      expect(memory_client).not_to receive(:migrate_tier)
      expect(client.phase_memory_audit).to include(maintenance: :background, decayed: 0, pruned: 0, migrated: 0)
    end

    it 'identifies consolidation candidates' do
      t = trace_helper.new_trace(type: :episodic, content_payload: {})
      t[:reinforcement_count] = 10
      t[:strength] = 0.3
      memory_store.write_trace(trace: t)
      client.phase_memory_audit
      expect(memory_store.trace(trace_id: t[:trace_id])[:consolidation_candidate]).to be true
      expect(memory_store).not_to receive(:write_trace)
      expect(client.phase_memory_audit).to include(consolidation_candidates: 1)
    end
  end

  describe '#phase_association_walk' do
    it 'returns walk results when unresolved traces exist' do
      t1 = trace_helper.new_trace(type: :episodic, content_payload: {}, emotional_intensity: 0.8, unresolved: true)
      t2 = trace_helper.new_trace(type: :semantic, content_payload: {})
      memory_store.write_trace(trace: t1)
      memory_store.write_trace(trace: t2)
      t1[:associated_traces] << t2[:trace_id]
      t2[:associated_traces] << t1[:trace_id]
      result = client.phase_association_walk
      expect(result[:walk_results]).to be_an(Array)
    end

    it 'returns empty when no unresolved traces' do
      memory_store.write_trace(trace: trace_helper.new_trace(type: :episodic, content_payload: {}))
      result = client.phase_association_walk
      expect(result[:walk_results]).to be_empty
    end
  end

  describe '#phase_contradiction_resolution' do
    it 'detects and resolves contradictions' do
      t1 = trace_helper.new_trace(type: :trust, content_payload: {},
                                  domain_tags: ['reliability'], emotional_valence: 0.8, emotional_intensity: 0.9)
      t2 = trace_helper.new_trace(type: :trust, content_payload: {},
                                  domain_tags: ['reliability'], emotional_valence: -0.7, emotional_intensity: 0.2)
      t2[:last_reinforced] = Time.now.utc - 86_400
      memory_store.write_trace(trace: t1)
      memory_store.write_trace(trace: t2)
      result = client.phase_contradiction_resolution
      expect(result[:detected]).to be >= 1
    end
  end

  describe '#phase_identity_entropy_check' do
    it 'returns entropy assessment' do
      result = client.phase_identity_entropy_check
      expect(result).to have_key(:entropy)
      expect(result).to have_key(:classification)
    end
  end

  describe '#phase_agenda_formation' do
    it 'builds agenda from collected phase data' do
      t = trace_helper.new_trace(type: :episodic, content_payload: {}, unresolved: true, emotional_intensity: 0.7)
      memory_store.write_trace(trace: t)
      client.phase_memory_audit
      client.phase_association_walk
      client.phase_contradiction_resolution
      client.phase_identity_entropy_check
      result = client.phase_agenda_formation
      expect(result).to have_key(:agenda_items)
    end
  end

  describe '#phase_agenda_formation mind_growth integration' do
    before do
      client.phase_memory_audit
    end

    context 'when MindGrowth is available and returns gap items' do
      let(:gap_items) do
        [{ type: :architectural_gap, content: { gap_name: :memory, model: :target_distribution, coverage: 0.03 }, weight: 0.7 }]
      end

      before do
        stub_const('Legion::Extensions::MindGrowth::Runners::DreamIdeation', Class.new)
        allow(Legion::Extensions::MindGrowth::Runners::DreamIdeation)
          .to receive(:dream_agenda_items)
          .and_return({ success: true, items: gap_items, count: 1 })
      end

      it 'preserves the type and evidence from Mind Growth through consolidation' do
        result = client.phase_agenda_formation
        expect(result[:agenda_items]).to eq(1)
        expect(client.dream_store.agenda.first).to include(gap_items.first)
        expect(client.phase_consolidation_commit).to include(traces_written: 1)
        trace = memory_store.all_traces.find { |item| item.dig(:content_payload, :dream_agenda) == :architectural_gap }
        expect(trace.fetch(:content_payload)).to include(gap_items.first[:content])
      end

      it 'fills only spare agenda slots with the highest-weight gaps' do
        limit = Legion::Extensions::Agentic::Imagination.settings[:dream][:agenda_max_items]
        original = Array.new(limit - 1) { |i| { type: :curious, content: { description: "question #{i}" }, weight: 0.3 } }
        allow(Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer).to receive(:available?).and_return(true)
        allow(Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer)
          .to receive(:synthesize_agenda).and_return(original.freeze)
        gap_items << gap_items.first.merge(weight: 1.0, content: { gap_name: :reasoning, model: :target_distribution, coverage: 0.0 })
        gap_items << gap_items.first.merge(weight: 0.1)

        expect(client.phase_agenda_formation).to eq(agenda_items: limit)
        expect(client.dream_store.agenda.map { |item| item[:content] }).to eq(original.map { |item| item[:content] } + [gap_items[1][:content]])
      end

      it 'keeps a full agenda intact without running gap analysis' do
        limit = Legion::Extensions::Agentic::Imagination.settings[:dream][:agenda_max_items]
        limit.times { |index| client.dream_store.add_agenda_item(type: :curious, content: { index: index }, weight: 0.5) }
        before = client.dream_store.agenda.dup

        expect(client.phase_agenda_formation).to eq(agenda_items: limit)
        expect(client.dream_store.agenda).to eq(before)
        expect(Legion::Extensions::MindGrowth::Runners::DreamIdeation).not_to have_received(:dream_agenda_items)
      end

      it 'calls dream_agenda_items on DreamIdeation' do
        client.phase_agenda_formation
        expect(Legion::Extensions::MindGrowth::Runners::DreamIdeation).to have_received(:dream_agenda_items)
      end
    end

    context 'when MindGrowth is not defined' do
      it 'builds agenda without error' do
        result = client.phase_agenda_formation
        expect(result).to have_key(:agenda_items)
      end
    end

    context 'when MindGrowth raises an error' do
      before do
        stub_const('Legion::Extensions::MindGrowth::Runners::DreamIdeation', Class.new)
        allow(Legion::Extensions::MindGrowth::Runners::DreamIdeation)
          .to receive(:dream_agenda_items)
          .and_raise(StandardError, 'connection refused')
      end

      it 'rescues the error and agenda formation continues' do
        result = client.phase_agenda_formation
        expect(result).to have_key(:agenda_items)
      end
    end
  end

  describe '#phase_consolidation_commit' do
    it 'writes to the supplied partition instead of the default store' do
      other = Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new(partition_id: 'other')
      client.dream_store.add_agenda_item(type: :curious, content: { path: %w[a b] }, weight: 0.8)
      expect(client.phase_consolidation_commit(store: other)).to include(traces_written: 1)
      expect(other.all_traces.first[:partition_id]).to eq('other')
      expect(memory_store.count).to eq(0)
    end

    it 'does not count a rejected trace or discard the pending observation' do
      client.dream_store.add_agenda_item(type: :curious, content: {}, weight: 0.8)
      allow(memory_store).to receive(:write_trace).and_return(nil)
      expect(client.phase_consolidation_commit).to include(traces_written: 0, dream_store_cleared: false, error: :trace_write_failed)
      expect(client.dream_store.agenda.size).to eq(1)
    end

    it 'leaves unresolved traces pending when agenda generation is disabled' do
      trace = trace_helper.new_trace(type: :episodic, content_payload: {}, unresolved: true)
      memory_store.write_trace(trace: trace)
      Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { agenda_max_items: 0 } } } }) do
        result = client.execute_dream_cycle
        expect(result[:phases][:consolidation_commit][:traces_written]).to eq(0)
      end
      expect(memory_store.trace(trace_id: trace[:trace_id])[:unresolved]).to be(true)
    end

    it 'writes agenda traces to memory and clears dream store' do
      client.dream_store.add_agenda_item(type: :curious, content: { path: %w[a b] }, weight: 0.8)
      result = client.phase_consolidation_commit
      expect(result[:traces_written]).to eq(1)
      expect(result[:dream_store_cleared]).to be true
    end
  end

  describe '#phase_knowledge_promotion' do
    it 'counts only successful writes through the optional Apollo runner' do
      knowledge = Module.new
      stub_const('Legion::Extensions::Apollo::Runners::Knowledge', knowledge)
      allow(knowledge).to receive(:handle_ingest).and_return(
        { success: false, error: 'apollo_data_not_available' }, { success: true, entry_id: 3 }
      )
      data = { contradictions: [{ resolution: :resolved, reasoning: 'one' }, { resolution: :resolved, reasoning: 'two' }] }
      expect(client.phase_knowledge_promotion(data: data)).to eq(promoted: 1)
      expect(knowledge).to have_received(:handle_ingest).twice
    end
  end
end
