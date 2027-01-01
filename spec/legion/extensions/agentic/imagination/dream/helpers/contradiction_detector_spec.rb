# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Imagination::Dream::Helpers::ContradictionDetector do
  let(:trace_helper) { Legion::Extensions::Agentic::Memory::Trace::Helpers::Trace }
  let(:store) { Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new }

  describe '.detect' do
    it 'limits work to new pairs across overlapping tags and excludes prior suggestions and personal traces' do
      rows = Array.new(8) do |i|
        trace_helper.new_trace(type: :semantic, content_payload: "Note #{i}", domain_tags: %w[status shared],
                               emotional_valence: i.even? ? 0.8 : -0.8)
      end
      store.write_trace(trace: rows.shift.merge(content_payload: { owner_id: 'owner', text: 'personal' }))
      store.write_trace(trace: rows.shift.merge(content_payload: { dream_agenda: :curious, description: 'prior check' }))
      rows.each { |row| store.write_trace(trace: row) }
      allowed = rows.map { |row| row[:trace_id] }
      first = described_class.detect(store: store)
      expect(first.size).to eq(3)
      signatures = first.to_set { |row| row[:signature] }
      Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { contradiction_pair_limit: 100 } } } }) do
        second = described_class.detect(store: store, reviewed: signatures)
        expect(second.size).to eq(6)
        expect((first + second).map { |row| row[:trace_ids] }.uniq.size).to eq(9)
        expect((first + second).flat_map { |row| row[:trace_ids] }.uniq).to match_array(allowed)
      end
    end

    it 'does no scan at zero and rejects malformed pair limits' do
      expect(store).not_to receive(:traces_by_type)
      Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { contradiction_pair_limit: 0 } } } }) do
        expect(described_class.detect(store: store)).to be_empty
      end
      Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { contradiction_pair_limit: -1 } } } }) do
        expect { described_class.detect(store: store) }.to raise_error(ArgumentError, /contradiction_pair_limit/)
      end
    end

    it 'finds contradictions between same-domain traces with opposing valence' do
      t1 = trace_helper.new_trace(
        type:                :trust,
        content_payload:     'partner was reliable',
        domain_tags:         ['partner_reliability'],
        emotional_valence:   0.8,
        emotional_intensity: 0.7
      )
      t2 = trace_helper.new_trace(
        type:                :trust,
        content_payload:     'partner was unreliable',
        domain_tags:         ['partner_reliability'],
        emotional_valence:   -0.7,
        emotional_intensity: 0.6
      )
      store.write_trace(trace: t1)
      store.write_trace(trace: t2)

      results = described_class.detect(store: store)
      expect(results.size).to eq(1)
      expect(results.first[:trace_ids]).to contain_exactly(t1[:trace_id], t2[:trace_id])
      expect(results.first[:domain]).to eq('partner_reliability')
      expect(results.first).to have_key(:valence_a)
      expect(results.first).to have_key(:valence_b)
    end

    it 'ignores traces in different domains' do
      t1 = trace_helper.new_trace(
        type:                :trust,
        content_payload:     'domain a positive',
        domain_tags:         ['domain_a'],
        emotional_valence:   0.8,
        emotional_intensity: 0.7
      )
      t2 = trace_helper.new_trace(
        type:                :trust,
        content_payload:     'domain b negative',
        domain_tags:         ['domain_b'],
        emotional_valence:   -0.8,
        emotional_intensity: 0.7
      )
      store.write_trace(trace: t1)
      store.write_trace(trace: t2)

      results = described_class.detect(store: store)
      expect(results).to be_empty
    end

    it 'ignores same-valence-direction traces' do
      t1 = trace_helper.new_trace(
        type:                :semantic,
        content_payload:     'positive belief one',
        domain_tags:         ['belief_a'],
        emotional_valence:   0.6,
        emotional_intensity: 0.5
      )
      t2 = trace_helper.new_trace(
        type:                :semantic,
        content_payload:     'positive belief two',
        domain_tags:         ['belief_a'],
        emotional_valence:   0.8,
        emotional_intensity: 0.5
      )
      store.write_trace(trace: t1)
      store.write_trace(trace: t2)

      results = described_class.detect(store: store)
      expect(results).to be_empty
    end

    it 'only scans trust and semantic trace types' do
      t1 = trace_helper.new_trace(
        type:                :episodic,
        content_payload:     'positive episode',
        domain_tags:         ['shared_domain'],
        emotional_valence:   0.9,
        emotional_intensity: 0.8
      )
      t2 = trace_helper.new_trace(
        type:                :episodic,
        content_payload:     'negative episode',
        domain_tags:         ['shared_domain'],
        emotional_valence:   -0.9,
        emotional_intensity: 0.8
      )
      store.write_trace(trace: t1)
      store.write_trace(trace: t2)

      results = described_class.detect(store: store)
      expect(results).to be_empty
    end
  end

  describe '.resolve' do
    let(:recent_trace) do
      t = trace_helper.new_trace(
        type:                :trust,
        content_payload:     'recent strong trace',
        domain_tags:         ['reliability'],
        emotional_valence:   0.8,
        emotional_intensity: 0.9
      )
      store.write_trace(trace: t)
      t
    end

    let(:old_trace) do
      t = trace_helper.new_trace(
        type:                :trust,
        content_payload:     'old weak trace',
        domain_tags:         ['reliability'],
        emotional_valence:   -0.7,
        emotional_intensity: 0.1
      )
      t[:last_reinforced] = Time.now.utc - 86_400
      store.write_trace(trace: t)
      t
    end

    it 'reinforces the winner and decays the loser with recency_weighted strategy' do
      recent_trace
      old_trace

      winner_strength_before = recent_trace[:strength]
      loser_strength_before = old_trace[:strength]

      result = described_class.resolve(
        trace_ids: [recent_trace[:trace_id], old_trace[:trace_id]],
        store:     store,
        strategy:  :recency_weighted
      )

      expect(result[:resolution]).to eq(:resolved)
      expect(result[:winner_id]).to eq(recent_trace[:trace_id])
      expect(result[:loser_id]).to eq(old_trace[:trace_id])

      winner = store.trace(trace_id: recent_trace[:trace_id])
      loser  = store.trace(trace_id: old_trace[:trace_id])

      expect(winner[:strength]).to be > winner_strength_before
      expect(loser[:strength]).to be < loser_strength_before
    end

    it 'returns unresolvable when traces are equally weighted' do
      now = Time.now.utc

      t1 = trace_helper.new_trace(
        type:                :trust,
        content_payload:     'equal trace one',
        domain_tags:         ['shared'],
        emotional_valence:   0.6,
        emotional_intensity: 0.5
      )
      t1[:last_reinforced] = now
      store.write_trace(trace: t1)

      t2 = trace_helper.new_trace(
        type:                :trust,
        content_payload:     'equal trace two',
        domain_tags:         ['shared'],
        emotional_valence:   -0.6,
        emotional_intensity: 0.5
      )
      t2[:last_reinforced] = now
      store.write_trace(trace: t2)

      result = described_class.resolve(
        trace_ids: [t1[:trace_id], t2[:trace_id]],
        store:     store,
        strategy:  :recency_weighted
      )

      expect(result[:resolution]).to eq(:unresolvable)
    end

    it 'persists a model verdict through the public Memory write API' do
      ids = [recent_trace[:trace_id], old_trace[:trace_id]]
      verdict = { resolution: :resolved, winner_id: ids.last, loser_id: ids.first, reasoning: 'Reviewed the evidence' }
      expect(store).to receive(:write_trace).with(trace: hash_including(trace_id: ids.last)).and_call_original
      expect(store).to receive(:write_trace).with(trace: hash_including(trace_id: ids.first)).and_call_original
      expect(described_class.resolve(trace_ids: ids, store: store, verdict: verdict)).to eq(verdict)
      expect(store.trace(trace_id: ids.last)[:strength]).to be > old_trace[:strength]
    end
  end
end
