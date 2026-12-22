# frozen_string_literal: true

require 'tmpdir'
require 'legion/json'

RSpec.describe Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence do
  let(:now) { Time.utc(2026, 12, 1) }
  let(:store) { Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new }
  let(:journal) { Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal }
  let(:prompts) { [] }
  let(:llm) { Module.new }
  let(:result) { Struct.new(:message) }

  def trace(id:, content:, age: 0, **extra)
    {
      trace_id: id.to_s, trace_type: :episodic, content_payload: content,
      created_at: now - age, last_reinforced: now - age, emotional_intensity: 0.65,
      strength: 0.5, unresolved: true, origin: :direct_experience
    }.merge(extra)
  end

  def choose(rows:, context: [], previous: [], **)
    described_class.select(traces: rows + context, unresolved: rows, history: previous, now: now)
  end

  def with_policy(**limits, &)
    Legion::Settings.with_overlay({ extensions: { agentic: { imagination: { dream: { context: limits } } } } }, &)
  end

  def fresh_client
    memory = Legion::Extensions::Agentic::Memory::Trace::Client.new(store: store)
    Legion::Extensions::Agentic::Imagination::Dream::Client.new(memory: memory)
  end

  def seed(payload:, **extra)
    helper = Legion::Extensions::Agentic::Memory::Trace::Helpers::Trace
    store.write_trace(trace: helper.new_trace(type: :episodic, content_payload: payload, unresolved: true, emotional_intensity: 0.7, **extra))
  end

  it 'ranks by the live goal and recency independently of insertion order' do
    old = trace(id: 1, content: 'rollback prior contract', age: 604_800)
    new_check = trace(id: 2, content: 'rollback prior contract validation')
    other = trace(id: 3, content: 'budget review')
    goal = trace(id: 4, content: { goal: 'rollback prior contract' }, unresolved: false)
    with_policy(trace_limit: 1) do
      [old, new_check, other].permutation.each do |rows|
        first = choose(rows: rows, context: [goal])[:unresolved_traces].first
        expect(first[:trace_id]).to eq('2')
      end
      new_goal = trace(id: 5, content: { goal: 'budget review' }, unresolved: false)
      first = choose(rows: [new_check, other], context: [new_goal])[:unresolved_traces].first
      expect(first[:trace_id]).to eq('3')
    end
  end

  it 'favors new evidence over the same words under a new ID, without identifying different people' do
    rows = [trace(id: 1, content: 'Répéter ce test'), trace(id: 2, content: 'RÉPÉTER  ce test'),
            trace(id: 3, content: 'une autre question', age: 100)]
    expect(choose(rows: rows)[:unresolved_traces].length).to eq(2)
    with_policy(trace_limit: 1) do
      first = choose(rows: rows)
      second = choose(rows: rows, previous: [{ signatures: first[:signatures], narrative: 'Ancien essai.' }])
      expect(second[:unresolved_traces].first[:trace_id]).to eq('3')
      expect(second[:previous_narrations]).to eq(['Ancien essai.'])
    end
  end

  it 'excludes private rows, identity metadata, prior outputs and imitation model preferences' do
    rows = [trace(id: 1, content: 'private', domain_tags: ['OWNER:one']),
            trace(id: 2, content: { 'identity' => 'other', 'goal' => 'private' }),
            trace(id: 3, content: { dream_agenda: 'corrective', description: 'old generated task' }),
            trace(id: 4, content: { goal: 'guessed', source: :llm }),
            trace(id: 5, content: { preference: 'other person' }, domain_tags: ['partner:two']),
            trace(id: 6, content: 'previous prose', domain_tags: ['dream:unresolved'])]
    expect(choose(rows: rows)).to include(unresolved_traces: [], partner_context: [], signatures: [])
  end

  it 'retains distinct outcomes after a shared long prefix and includes the last twelve scoped narrations' do
    prefix = '日本語の観測 ' * 700
    rows = Array.new(70) { |i| trace(id: i, content: "#{prefix}outcome #{i}", age: i) }
    history = Array.new(13) { |i| { signatures: [], narrative: "dream #{i}" } }
    result = choose(rows: rows, previous: history)
    expect(result[:evidence].map { |row| row[:content_payload] }).to eq(rows.first(64).map { |row| row[:content_payload] })
    expect(result[:previous_narrations]).to eq(history.last(12).map { |row| row[:narrative] })
  end

  it 'does not normalize thousands of observations that cannot beat the current winners' do
    rows = Array.new(2500) { |i| trace(id: i, content: "Long field #{i}", age: i) }
    allow(described_class).to receive(:normalize).and_call_original
    with_policy(trace_limit: 3, recent_limit: 0) do
      selected = choose(rows: rows.reverse)[:evidence]
      expect(selected.map { |row| row[:trace_id] }).to eq(%w[0 1 2])
    end
    expect(described_class).to have_received(:normalize).at_most(4).times
  end

  it 'reaches fresh older work behind private, identical and already used records' do
    old = trace(id: 'old', content: 'A different outcome', age: 20_000)
    repeated = Array.new(60) { |i| trace(id: i, content: 'Same suggestion', age: i) }
    hidden = trace(id: 'hidden', content: 'Private observation', domain_tags: ['owner:other'])
    history = [{ signatures: choose(rows: repeated)[:signatures] }]
    with_policy(trace_limit: 1) do
      next_sample = choose(rows: repeated + [hidden, old], previous: history)
      expect(next_sample[:evidence].first[:trace_id]).to eq('old')
      expect(next_sample[:new_evidence_count]).to eq(1)
    end
  end

  it 'normalizes a repeated public excerpt once per selection and still ranks each occurrence' do
    repeated = "Résumé\t試験 " * 250
    rows = Array.new(300) { |i| trace(id: i, content: repeated, age: i) }
    rows << trace(id: 'older', content: 'Different observation', age: 1000)
    rows << trace(id: 'hidden', content: repeated, domain_tags: ['owner:other'])
    allow(described_class).to receive(:normalize).and_call_original
    with_policy(trace_limit: 2) do
      2.times do
        selection = choose(rows: rows.reverse)
        expect(selection[:evidence].map { |row| row[:trace_id] }).to eq(%w[0 older])
      end
    end
    expect(described_class).to have_received(:normalize).with(text: repeated.strip).twice
  end

  it 'preserves the signatures of whitespace, control characters and multilingual text in previous journals' do
    samples = [(0..127).map(&:chr).join.force_encoding('UTF-8'), "  MIXED \t \r\n \f\v Trace  ", "Straße\u00a0Ａ\t日本語 e\u0301"]
    samples.each do |text|
      expected = text.unicode_normalize(:nfkc).downcase(:fold).gsub(/[[:space:]]+/, ' ').strip
      signature = Digest::SHA256.hexdigest(expected)
      selection = choose(rows: [trace(id: 1, content: text)], previous: [{ signatures: [signature] }])
      expect(selection).to include(signatures: [signature], new_evidence_count: 0)
    end
  end

  it 'does not reuse a valid text signature for identical bytes in an incompatible encoding' do
    rows = [trace(id: 1, content: 'plain'), trace(id: 2, content: 'plain'.b, age: 1)]
    expect { choose(rows: rows) }.to raise_error(Encoding::CompatibilityError)
  end

  it 'uses bounded multilingual excerpts and honors zero capacity' do
    row = trace(id: 1, content: '日本語の文字列')
    with_policy(trace_bytes: 7) do
      text = choose(rows: [row])[:unresolved_traces].first[:content_payload]
      expect(text).to eq('日本')
    end
    with_policy(trace_limit: 0, recent_limit: 0) do
      expect(choose(rows: [row])).to include(unresolved_traces: [], partner_context: [])
    end
    with_policy(trace_bytes: 0) { expect { choose(rows: [row]) }.to raise_error(ArgumentError, /trace_bytes/) }
    with_policy(prompt_bytes: false) { expect { choose(rows: [row]) }.to raise_error(ArgumentError, /prompt_bytes/) }
    with_policy(half_life_seconds: 0) { expect { choose(rows: [row]) }.to raise_error(ArgumentError) }
  end

  describe 'scheduled dream prompts' do
    around do |example|
      Dir.mktmpdir('dream') do |dir|
        @directory = dir
        policy = { journal_directory: dir, context: { trace_limit: 2, history_limit: 1 } }
        Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: policy } } }) { example.run }
      end
    end

    before do
      stub_const('Legion::LLM', llm)
      stub_const('Legion::LLM::LLMError', Class.new(StandardError))
      allow(llm).to receive(:started?).and_return(true)
      allow(llm).to receive(:chat) do |message:, caller:, system:, tools:, tool_choice:, debate:, tokens:|
        expect(system).to include('Earlier narrations')
        expect(tokens).to eq(max: 32_768)
        expect(tools).to be_empty
        expect(tool_choice).to eq(mode: :none)
        expect(debate).to be(false)
        op = caller[:operation]
        prompts << [op, Legion::JSON.load(message.lines.last)]
        reply = op == :synthesize_agenda ? 'ITEM: curious | 0.6 | Compare the two readings' : "Reflection #{prompts.length}"
        result.new({ content: reply })
      end
    end

    it 'passes complete evidence and scoped reflection text into both calls across fresh clients' do
      note = "#{'読んだ内容 ' * 1450}distinct ending"
      past = "#{'Earlier readings. ' * 520}first ending"
      enhancer = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer
      allow(enhancer).to receive(:narrate_journal).and_return(past)
      seed(payload: 'The first observation')
      fresh_client.execute_dream_cycle
      allow(enhancer).to receive(:narrate_journal).and_call_original
      seed(payload: note)
      fresh_client.execute_dream_cycle
      expect(prompts.map(&:first)).to eq(%i[synthesize_agenda synthesize_agenda narrate_journal])
      prompts.last(2).map(&:last).each do |data|
        expect(data[:evidence].map { |row| row[:evidence] }).to include(note)
        expect(data[:previous_narrations]).to eq([past])
        expect(Legion::JSON.dump(data).bytesize).to be > 12_288
      end
    end

    it 'honors a configured JSON ceiling without splitting an observation or reversing prior dreams' do
      enhancer = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer
      evidence = [{ content_payload: '日' * 200 }, { content_payload: 'read "two"' }]
      data = { evidence: evidence, previous_narrations: %w[older newer] }
      with_policy(prompt_bytes: 160) { enhancer.narrate_journal(results: {}, phase_data: data) }
      expect(prompts.last.last).to include(previous_narrations: %w[older newer], evidence: [{ kind: nil, evidence: 'read "two"' }])
      expect(Legion::JSON.dump(prompts.last.last).bytesize).to be <= 160
    end

    it 'defers an unserved agenda without committing traces or marking the selection as reviewed' do
      seed(payload: 'Review the whole migration report')
      error = Legion::LLM::LLMError.new('no offering can admit this request')
      enhancer = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer
      allow(enhancer).to receive(:handle_exception)
      allow(llm).to receive(:chat).and_raise(error)
      2.times { expect(fresh_client.execute_dream_cycle[:status]).to eq(:deferred) }
      expect(enhancer).to have_received(:handle_exception).with(error, level: :warn, operation: :synthesize_agenda).twice
      expect(llm).to have_received(:chat).twice
      expect(store.all_traces.size).to eq(1)
      expect(Dir.children(@directory)).to be_empty
      allow(llm).to receive(:chat) do |message:, caller:, **|
        prompts << [caller[:operation], Legion::JSON.load(message.lines.last)]
        result.new({ content: 'A valid reflection.' })
      end
      fresh_client.execute_dream_cycle
      expect(prompts.map(&:first)).to eq(%i[synthesize_agenda narrate_journal])
      expect(prompts.last.last[:evidence].first[:evidence]).to eq('Review the whole migration report')
    end

    it 'can finish a mechanical agenda offline without writing the same traces on each cycle' do
      allow(llm).to receive(:started?).and_return(false)
      seed(payload: 'A release reader failed')
      expect(fresh_client.execute_dream_cycle[:status]).to eq(:completed)
      after_first = store.all_traces.size
      expect(after_first).to be > 1
      fresh_client.execute_dream_cycle
      expect(store.all_traces.size).to eq(after_first)
      expect(llm).not_to have_received(:chat)
    end

    it 'defers before touching memory during shutdown' do
      Legion::Settings.with_overlay(client: { shutting_down: true }) do
        expect(store).not_to receive(:all_traces)
        expect(fresh_client.execute_dream_cycle).to include(status: :deferred, reason: :shutting_down, phases: {})
      end
      expect(llm).not_to have_received(:chat)
      expect(Dir.children(@directory)).to be_empty
    end

    it 'starts no journal request or agenda commit if shutdown began during the first inference' do
      seed(payload: 'Wait for the reader check')
      before_stop = Legion::Settings[:client].dup
      begin
        allow(llm).to receive(:chat) do |caller:, **|
          expect(caller[:operation]).to eq(:synthesize_agenda)
          Legion::Settings[:client][:shutting_down] = true
          result.new({ content: 'ITEM: curious | 0.8 | Repeat the read' })
        end
        response = fresh_client.execute_dream_cycle
        expect(response).to include(status: :deferred, reason: :shutting_down)
        expect(response[:phases].keys.last).to eq(:agenda_formation)
        expect(llm).to have_received(:chat).once
        expect(Dir.children(@directory)).to be_empty
        expect(store.all_traces.size).to eq(1)
      ensure
        Legion::Settings[:client].replace(before_stop)
      end
      allow(llm).to receive(:chat).and_return(result.new({ content: 'A fresh reflection' }))
      expect(fresh_client.execute_dream_cycle[:status]).to eq(:completed)
      expect(Dir.children(@directory).size).to eq(1)
    end

    it 'rotates the live sample, reuses only the most recent scoped narrative, and leaves every original issue open' do
      8.times { |i| seed(payload: { event: "signal #{i}" }) }
      seed(payload: { goal: 'Verify the changed schema', outcome: 'The previous reader failed' })
      ids = store.all_traces.map { |row| row[:trace_id] }
      3.times { expect(fresh_client.execute_dream_cycle[:status]).to eq(:completed) }
      expect(prompts.map(&:first)).to eq(%i[synthesize_agenda narrate_journal] * 3)
      first, narration, next_agenda, next_narration, last_agenda = prompts.map(&:last)
      expect(first[:evidence]).to eq(narration[:evidence])
      expect(first[:evidence] & next_agenda[:evidence]).to be_empty
      expect(next_agenda[:evidence]).to eq(next_narration[:evidence])
      expect(first[:partner_context].first).to include('Verify the changed schema')
      expect(narration[:proposed_checks].first.dig(:proposal, :description)).to eq('Compare the two readings')
      expect(next_agenda[:previous_narrations]).to eq(['Reflection 2'])
      expect(next_narration[:previous_narrations]).to eq(['Reflection 2'])
      expect(last_agenda[:previous_narrations]).to eq(['Reflection 4'])
      expect(ids.all? { |id| store.trace(trace_id: id)[:unresolved] }).to be(true)
      expect(Dir.children(@directory).size).to eq(3)
    end

    it 'does not pull unscoped history, other instances or other partitions into a prompt' do
      seed(payload: 'Current observation')
      File.write(File.join(@directory, 'dream-2026-01-01_000000.md'), "## Reflection\n\nlegacy")
      Legion::Settings.with_overlay(client: { name: 'first' }) { fresh_client.execute_dream_cycle }
      Legion::Settings.with_overlay(client: { name: 'second' }) do
        fresh_client.execute_dream_cycle
        expect(journal.recent(scope: journal.scope(partition: 'another'))).to be_empty
      end
      with_policy(history_limit: 0) { fresh_client.execute_dream_cycle }
      expect(prompts.map(&:last)).to all(satisfy { |values| !values.key?(:previous_narrations) })
    end
  end
end
