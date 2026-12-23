# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Imagination::Dream::Helpers::AssociationWalker do
  let(:trace_helper) { Legion::Extensions::Agentic::Memory::Trace::Helpers::Trace }
  let(:memory_store) { Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new }

  let(:trace_a) do
    trace_helper.new_trace(
      type:                :episodic,
      content_payload:     'Event A - high intensity unresolved',
      emotional_intensity: 0.9,
      unresolved:          true
    )
  end

  let(:trace_b) do
    trace_helper.new_trace(
      type:                :semantic,
      content_payload:     'Concept B',
      emotional_intensity: 0.3,
      unresolved:          false
    )
  end

  let(:trace_c) do
    trace_helper.new_trace(
      type:                :trust,
      content_payload:     'Trust C',
      emotional_intensity: 0.2,
      unresolved:          false
    )
  end

  before do
    # Link the graph before Memory snapshots the three records.
    trace_a[:associated_traces] << trace_b[:trace_id]
    trace_b[:associated_traces] << trace_a[:trace_id]
    trace_b[:associated_traces] << trace_c[:trace_id]
    trace_c[:associated_traces] << trace_b[:trace_id]

    memory_store.write_trace(trace: trace_a)
    memory_store.write_trace(trace: trace_b)
    memory_store.write_trace(trace: trace_c)
  end

  describe '.walk' do
    it 'returns walk results with novelty scores' do
      logs = []
      allow(described_class.log).to receive(:debug) { |&event| logs << event.call }
      results = described_class.walk(store: memory_store, start_id: trace_a[:trace_id])
      expect(logs).to include(a_string_including("action=association_walk paths=2 novel=#{results.size}"))
      expect(results).not_to be_empty
      expect(results.first).to have_key(:novelty_score)
      expect(results.first).to have_key(:trace_id)
      expect(results.first).to have_key(:depth)
      expect(results.first).to have_key(:path)
    end

    it 'filters results below novelty threshold' do
      results = described_class.walk(
        store:             memory_store,
        start_id:          trace_a[:trace_id],
        novelty_threshold: 1.0
      )
      expect(results).to be_empty
    end

    it 'scores novel paths higher than previously traversed paths' do
      first_results = described_class.walk(
        store:             memory_store,
        start_id:          trace_a[:trace_id],
        novelty_threshold: 0.0
      )
      expect(first_results).not_to be_empty

      known = Set.new(first_results.map { |r| r[:path].join('->') })

      # All paths now known — novelty scores drop to 0.0, below the default threshold
      second_results = described_class.walk(
        store:       memory_store,
        start_id:    trace_a[:trace_id],
        known_paths: known
      )
      expect(second_results).to be_empty
    end

    it 'respects max_hops' do
      results = described_class.walk(
        store:    memory_store,
        start_id: trace_a[:trace_id],
        max_hops: 1
      )
      results.each { |r| expect(r[:depth]).to be <= 1 }
    end

    it 'drops the entire route when an intermediate record is no longer public' do
      hidden = memory_store.trace(trace_id: trace_b[:trace_id])
      memory_store.write_trace(trace: hidden.merge(content_payload: { owner_id: 'private', text: 'hidden' }))
      result = described_class.walk(store: memory_store, start_id: trace_a[:trace_id], novelty_threshold: 0.0)
      expect(result).to be_empty
    end

    it 'rechecks a start that became restricted during traversal' do
      allow(memory_store).to receive(:walk_associations).and_wrap_original do |walk, **options|
        paths = walk.call(**options)
        current = memory_store.trace(trace_id: trace_a[:trace_id])
        memory_store.write_trace(trace: current.merge(content_payload: { owner_id: 'reader' }))
        paths
      end
      expect(described_class.walk(store: memory_store, start_id: trace_a[:trace_id])).to be_empty
    end

    it 'does not start a walk on an owner-bound store' do
      private_store = Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new(partition_id: 'fixture', identity: 'reader')
      expect(private_store).not_to receive(:walk_associations)
      expect(private_store).not_to receive(:all_traces)
      expect(described_class.select_start_trace(store: private_store)).to be_nil
      expect(described_class.walk(store: private_store, start_id: 'unused')).to be_empty
    end
  end

  describe '.select_start_trace' do
    it 'limits the preferred starts to the selected evidence and resolves live links through Memory' do
      hide_const('Legion::Extensions::Agentic::Memory::Trace::Helpers::PostgresStore')
      stronger = trace_helper.new_trace(type: :episodic, content_payload: 'Previously reviewed', emotional_intensity: 1.0)
      stronger[:associated_traces] << trace_b[:trace_id]
      memory_store.write_trace(trace: stronger)
      selected = [trace_a.slice(:trace_id, :trace_type, :content_payload)]
      expect(memory_store).not_to receive(:all_traces)
      expect(described_class.select_start_trace(store: memory_store, evidence: selected)[:trace_id]).to eq(trace_a[:trace_id])
    end

    it 'ignores self-links, missing links and inaccessible or weak neighbors' do
      weak = trace_helper.new_trace(type: :semantic, content_payload: 'Weak').merge(strength: 0.01)
      hidden = trace_helper.new_trace(type: :semantic, content_payload: { credential: 'private' })
      stale = trace_helper.new_trace(type: :semantic, content_payload: 'Forgotten').merge(storage_tier: :erased)
      highest = trace_helper.new_trace(type: :episodic, content_payload: 'Disconnected', emotional_intensity: 1.0)
      highest[:associated_traces].push(highest[:trace_id], 'missing', weak[:trace_id], hidden[:trace_id], stale[:trace_id])
      [weak, hidden, stale, highest].each { |trace| memory_store.write_trace(trace: trace) }
      selected = [trace_a, highest]
      result = described_class.select_start_trace(store: memory_store, evidence: selected)
      expect(result[:trace_id]).to eq(trace_a[:trace_id])

      Legion::Settings.with_overlay(extensions: { agentic: { memory: { trace_query: { min_strength: 0.0 } } } }) do
        expect(described_class.select_start_trace(store: memory_store, evidence: selected)[:trace_id]).to eq(highest[:trace_id])
      end
    end

    it 'rechecks a selected source against the live store before trusting it' do
      hidden = memory_store.trace(trace_id: trace_a[:trace_id])
      memory_store.write_trace(trace: hidden.merge(content_payload: { dream_agenda: :curious }))
      expect(described_class.select_start_trace(store: memory_store, evidence: [trace_a])).to be_nil
    end

    it 'finds a public edge beyond a stronger excluded neighbor when ordinary retrieval has a one-item limit' do
      hidden = trace_helper.new_trace(type: :semantic, content_payload: { credential: 'hidden' }).merge(strength: 1.0)
      memory_store.write_trace(trace: hidden)
      source = memory_store.trace(trace_id: trace_a[:trace_id])
      source[:associated_traces] << hidden[:trace_id]
      memory_store.write_trace(trace: source)
      path = [trace_a, trace_b, trace_c].map { |item| item[:trace_id] }
      Legion::Settings.with_overlay(extensions: { agentic: { memory: { trace_query: { association_limit: 1 } } } }) do
        expect(memory_store.associated_traces(trace_id: path.first).first[:trace_id]).to eq(hidden[:trace_id])
        expect(described_class.select_start_trace(store: memory_store, evidence: [trace_a])[:trace_id]).to eq(path.first)
        expect(described_class.walk(store: memory_store, start_id: path.first)).to contain_exactly(hash_including(path: path))
        expect(described_class.public_path(store: memory_store, path: path).map { |row| row[:trace_id] }).to eq(path)
      end
    end

    it 'bounds candidate reads and does not fall back to the full store when the selection has no usable link' do
      isolated = trace_helper.new_trace(type: :episodic, content_payload: 'Isolated event', emotional_intensity: 1.0)
      memory_store.write_trace(trace: isolated)
      expect(memory_store).not_to receive(:all_traces)
      expect(memory_store).not_to receive(:trace)
      expect(memory_store).to receive(:associated_traces).once.with(hash_including(trace_id: isolated[:trace_id])).and_call_original
      dream = { context: { trace_limit: 1 } }
      Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: dream } } }) do
        expect(described_class.select_start_trace(store: memory_store, evidence: [isolated, trace_a])).to be_nil
      end
      dream[:association_walk_hops] = 0
      Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: dream } } }) do
        expect(described_class.select_start_trace(store: memory_store, evidence: [trace_a])).to be_nil
      end
    end

    it 'returns the highest-salience unresolved episodic trace' do
      # Add a second unresolved episodic with lower intensity
      trace_d = trace_helper.new_trace(
        type:                :episodic,
        content_payload:     'Lower priority episodic',
        emotional_intensity: 0.4,
        unresolved:          true
      )
      memory_store.write_trace(trace: trace_d)

      result = described_class.select_start_trace(store: memory_store)
      expect(result).not_to be_nil
      expect(result[:trace_type]).to eq(:episodic)
      expect(result[:unresolved]).to be true
      expect(result[:trace_id]).to eq(trace_a[:trace_id])
    end

    it 'returns nil when no unresolved episodic traces exist' do
      # Only b and c are in a fresh store with no unresolved episodics
      fresh_store = Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new
      fresh_store.write_trace(trace: trace_b)
      fresh_store.write_trace(trace: trace_c)

      result = described_class.select_start_trace(store: fresh_store)
      expect(result).to be_nil
    end
  end
end
