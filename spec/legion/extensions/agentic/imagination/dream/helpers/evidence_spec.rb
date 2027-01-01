# frozen_string_literal: true

require 'tmpdir'
require 'legion/json'
require_relative 'dream_responses'

RSpec.describe Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence do
  let(:now) { Time.utc(2026, 12, 1) }
  let(:store) { Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new }
  let(:journal) { Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal }
  let(:prompts) { [] }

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

  it 'retains each admitted original before equal wording is reduced to one observation' do
    first = %w[observation original-a revision-1]
    second = %w[observation original-b revision-1]
    rows = [trace(id: 'first', content: { text: 'Shared observation', basis: [first] }),
            trace(id: 'relay', content: { text: 'Shared observation', basis: [first] }, origin: :derived_summary),
            trace(id: 'second', content: { text: 'Shared observation', basis: [second] })]
    selection = choose(rows: rows)
    expect(selection[:evidence].size).to eq(1)
    expect(selection[:new_evidence_count]).to eq(1)
    expect(selection[:source_ids]).to eq(%w[first relay second])
    expect(selection[:source_occurrences]).to eq(rows.map do |row|
      { field: :observations, text: 'text: Shared observation', trace_ids: [row[:trace_id]], basis: row.dig(:content_payload, :basis) }
    end)
    expect(selection[:source_occurrences].flat_map { |row| row[:basis] }.uniq).to eq([first, second])
    rows.first[:content_payload][:basis].first[2] = 'later-revision'
    expect(selection[:source_occurrences].first[:basis]).to eq([%w[observation original-a revision-1]])
  end

  it 'does not retain private or oversized companions of an admitted sentence' do
    rows = [trace(id: 'admitted', content: 'check this'),
            trace(id: 'oversized', content: "check#{' ' * 1000}this"),
            trace(id: 'private', content: 'check this', domain_tags: ['owner:other'])]
    budget = Legion::JSON.dump({ evidence: [{ kind: :episodic, evidence: 'check this', source_key: 's1' }] }).bytesize
    with_policy(prompt_bytes: budget, recent_limit: 0) do
      selected = choose(rows: rows)
      expect(selected[:source_ids]).to eq(['admitted'])
      expect(selected[:source_occurrences]).to eq([{ field: :observations, text: 'check this', trace_ids: ['admitted'], basis: [] }])
    end
  end

  it 'fits both ranked evidence and the final payload when the serializer indents nested values' do
    # Older MultiJson adapters can indent even when given pretty: false.
    allow(described_class).to receive(:json_dump) { |item| Legion::JSON.dump(item, pretty: true) }
    rows = [trace(id: 1, age: 100, content: "First café\nreview."), trace(id: 2, content: 'Second review.')]
    observations = rows.map { |row| described_class.observation(trace: row) }
    payload = { evidence: observations }
    actual = Legion::JSON.dump(payload, pretty: true).bytesize
    with_policy(prompt_bytes: actual - 1, trace_limit: 2, recent_limit: 0) do
      selection = described_class.select(traces: rows, unresolved: rows, history: [], history_ids: %w[1 2], now: now)
      expect(selection).to include(source_ids: ['1'], before_trace_id: '2')
      expect(described_class.pack(groups: payload, budget: actual - 1)).to eq(evidence: observations.first(1))
      expect(described_class.pack(groups: payload, budget: actual)).to eq(payload)
    end
  end

  it 'does not substitute an agenda default for a missing or unoffered workflow selection' do
    gap = { type: :architectural_gap, content: { question: 'Is an earlier route still failing?' } }
    choice = 'Does a later delivery on the selected route complete?'
    scope = { agenda_snapshot: [gap], workflow_reviews: [{ next_checks: { 'repeat' => choice } }] }

    expect(described_class.review(data: scope)).not_to have_key(:questions)
    expect(described_class.review(data: scope.merge(workflow_check: 'Unrelated instruction'))).not_to have_key(:questions)
    expect(described_class.review(data: scope.merge(workflow_check: choice))[:questions]).to eq([choice])
    expect(described_class.review(data: { agenda_snapshot: [gap] })[:questions]).to eq([gap.dig(:content, :question)])
  end

  it 'passes unverified issue reports as hypotheses and leaves observed findings in outcomes' do
    report = { type: :architectural_gap, content: { model: :repository_change, description: 'The issue reports a blank export.',
                                                 evidence: { kind: 'open_issue', verified: false } } }
    result = { type: :architectural_gap, content: { model: :repository_change, description: 'The export test failed.',
                                                 evidence: { kind: 'failed_checks', verified: true } } }
    view = described_class.review(data: { agenda_snapshot: [report, result], previous_checks: ['Inspect the sample.'] })
    expect(view).to include(outcomes: ['The export test failed.'], hypotheses: ['Inspect the sample.', 'The issue reports a blank export.'])
  end

  it 'stops sizing a full group after accepting whole rows and ignores oversized predecessors' do
    groups = { evidence: %w[large first unused] }
    visited = []
    selected = described_class.pack(groups: groups, budget: 100, capacities: { evidence: 1 }) do |row|
      visited << row
      row == 'large' ? 101 : Legion::JSON.dump(row).bytesize
    end
    expect(selected).to eq(evidence: ['first'])
    expect(visited).to eq(%w[large first])
    expect(described_class.pack(groups: groups, budget: nil, capacities: { evidence: 1 })).to eq(evidence: ['large'])
  end

  it 'honors the custom size of every evidence row with compact and indented JSON' do
    groups = { evidence: %w[expensive allowed], partner_context: ['A cue'] }
    [false, true].each do |indented|
      allow(described_class).to receive(:json_dump) { |item| Legion::JSON.dump(item, pretty: indented) }
      expected = { evidence: ['allowed'], partner_context: ['A cue'] }
      budget = Legion::JSON.dump(expected, pretty: indented).bytesize
      visited = []
      packed = described_class.pack(groups: groups, budget: budget) do |row|
        visited << row
        row == 'expensive' ? budget : Legion::JSON.dump(row).bytesize
      end
      expect(visited).to eq(groups[:evidence])
      expect(packed).to eq(expected)
    end
  end

  it 'makes progress on the oldest unreviewed work even with a higher ranked recent tail' do
    rows = [trace(id: 1, content: 'hidden', domain_tags: ['owner:other']), trace(id: 2, content: 'older', age: 600),
            trace(id: 3, content: 'already reviewed', age: 400), trace(id: 4, content: 'deferred', age: 300),
            trace(id: 5, content: 'recent')]
    prior = [{ signatures: [Digest::SHA256.hexdigest('already reviewed')], narrative: 'Previous work.' }]
    with_policy(trace_limit: 2) do
      selected = described_class.select(traces: rows, unresolved: rows, history: prior, now: now, history_ids: %w[1 2 3 4])
      expect(selected[:source_ids]).to eq(%w[2 5])
      expect(selected[:before_trace_id]).to eq('4')
    end
  end

  it 'resumes at the first unique record omitted by the encoded budget' do
    rows = [trace(id: 1, content: 'Older check for the release candidate', age: 500),
            trace(id: 2, content: 'OLDER check for the release candidate', age: 100),
            trace(id: 3, content: 'Check the status of the newest build')]
    with_policy(trace_limit: 3, prompt_bytes: 105) do
      first = described_class.select(traces: rows, unresolved: rows, history: [], now: now, history_ids: %w[1 2 3])
      expect(first[:source_ids]).to eq(%w[1 2])
      expect(first[:before_trace_id]).to eq('3')
      second = described_class.select(traces: rows, unresolved: rows, history: [first.slice(:signatures)], now: now, history_ids: ['3'])
      expect(second[:source_ids]).to eq(['3'])
      expect(second[:before_trace_id]).to be_nil
    end
  end

  it 'reports selected history positions relative to the latest cycle, skipping duplicates and empty notes' do
    lines = []
    allow(described_class.log).to receive(:debug) { |&event| lines << event.call }
    history = ['first', 'repeat', nil, 'repeat'].map { |text| { signatures: [], narrative: text } }
    result = choose(rows: [trace(id: 1, content: 'fresh')], previous: history)
    expect(result[:previous_narrations]).to eq(%w[first repeat])
    expect(lines).to include(a_string_including('action=select_evidence', 'admitted=1', 'prior_cycles=4', 'prior_offsets=[4, 1]'))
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

  it 'uses the same public fields for callers that project an observation directly' do
    raw = trace(id: 1, content: { 'goal' => 'verify', 'internal' => 'hidden' })
    expect(described_class.observation(trace: raw)).to eq(kind: :episodic, evidence: 'goal: verify')
    expect(described_class.observation(trace: raw.merge(domain_tags: ['OWNER:other']))).to be_nil
    expect(described_class.observation(trace: raw.merge(trace_type: 'identity'))).to be_nil
    expect(described_class.observation(trace: raw.merge(storage_tier: 'erased'))).to be_nil
    expect(described_class.observation(trace: raw.merge(content_payload: { 'goal' => 'verify', 'token' => 'hidden' }))).to be_nil
    expect(described_class.observation(trace: raw.merge(content_payload: ['unstructured']))).to be_nil
    expect(described_class.observation(trace: nil)).to be_nil
  end

  it 'retains distinct outcomes after a shared long prefix and includes the last twelve scoped narrations' do
    prefix = '日本語の観測 ' * 700
    rows = Array.new(70) { |i| trace(id: i, content: "#{prefix}outcome #{i}", age: i) }
    history = Array.new(13) { |i| { signatures: [], narrative: "dream #{i}" } }
    result = choose(rows: rows, previous: history)
    expect(result[:evidence].map { |row| row[:content_payload] }).to eq(rows.first(64).map { |row| row[:content_payload] })
    expect(result[:previous_narrations]).to eq(history.last(12).map { |row| row[:narrative] })
  end

  it 'keeps the most recent distinct narrations in time order without dropping any evidence signatures' do
    text = '¿Qué cambió?'
    previous = ['Older note.', text, '結果を照合する。', text, text, nil].each_with_index.map do |note, index|
      { signatures: [Digest::SHA256.hexdigest("input #{index}")], narrative: note }
    end
    rows = previous.each_index.map { |index| trace(id: index, content: "input #{index}") }
    with_policy(history_limit: 2) do
      chosen = choose(rows: rows, previous: previous)
      expect(chosen[:previous_narrations]).to eq(['結果を照合する。', text])
      expect(chosen[:new_evidence_count]).to eq(0)
    end
  end

  it 'counts escaped UTF-8 JSON and records only the observations and cues admitted to both requests' do
    note = "日本語 \"result\"\nnext\\check"
    rows = [trace(id: 1, content: note), trace(id: 2, content: 'another outcome' * 3, age: 30)]
    cues = [trace(id: 3, content: { goal: 'next' }, trace_type: :semantic),
            trace(id: 4, content: { goal: 'another goal' * 3 }, trace_type: :semantic, age: 30)]
    history = %w[earliest prior latest].map { |text| { signatures: [], narrative: text } }
    expected = { evidence: [{ kind: :episodic, evidence: note, source_key: 's1' }], partner_context: ['goal: next'], previous_narrations: %w[prior latest] }
    budget = Legion::JSON.dump(expected).bytesize
    with_policy(prompt_bytes: budget) do
      selection = choose(rows: rows, context: cues, previous: history)
      expect(selection[:evidence].map { |row| row[:content_payload] }).to eq([note])
      expect(selection[:unresolved_traces]).to eq(selection[:evidence])
      expect(selection[:partner_context]).to eq(expected[:partner_context])
      expect(selection[:previous_narrations]).to eq(expected[:previous_narrations])
      expect(selection[:signatures]).to eq([Digest::SHA256.hexdigest(note.tr("\n", ' ')), Digest::SHA256.hexdigest('goal: next')])
      expect(selection[:new_evidence_count]).to eq(2)
    end
    with_policy(prompt_bytes: budget - 1) do
      expect(choose(rows: rows, context: cues, previous: history)[:previous_narrations]).to eq(['latest'])
    end
  end

  it 'keeps oversized observations out of the ranking floor and allows an explicit unlimited budget' do
    large = trace(id: 1, content: '読' * 1000)
    small = trace(id: 2, content: 'intact', age: 100)
    budget = Legion::JSON.dump({ evidence: [{ kind: :episodic, evidence: 'intact', source_key: 's1' }] }).bytesize
    with_policy(prompt_bytes: budget, trace_limit: 1) do
      chosen = choose(rows: [large, small])
      expect(chosen[:evidence].map { |row| row[:trace_id] }).to eq(['2'])
      expect(chosen[:signatures]).to eq([Digest::SHA256.hexdigest('intact')])
      expect(chosen).not_to have_key(:prompt_too_small)
    end
    with_policy(prompt_bytes: nil) do
      expect(choose(rows: [large, small])[:evidence].map { |row| row[:content_payload] }).to eq([large[:content_payload], 'intact'])
    end
  end

  it 'finishes a partially admitted set without filling the next request with already reviewed rows' do
    rows = Array.new(5) { |i| trace(id: i, content: "observation #{i} " + ('界' * 60), age: i) }
    with_policy(prompt_bytes: 800) do
      first = choose(rows: rows)
      expect(first[:evidence].size).to eq(3)
      previous = [{ signatures: first[:signatures], narrative: 'Previous open check' }]
      second = choose(rows: rows, previous: previous)
      expect(second[:previous_narrations]).to eq(['Previous open check'])
      expect(second[:evidence].map { |row| row[:trace_id] }).to eq(%w[3 4])
      expect(second[:signatures] & first[:signatures]).to be_empty
      expect(second[:new_evidence_count]).to eq(2)
    end
  end

  it 'distinguishes a blocked new observation from an empty, private or already reviewed selection' do
    row = trace(id: 1, content: 'pending')
    private_row = trace(id: 2, content: { goal: 'hidden', owner_id: 'someone' })
    with_policy(prompt_bytes: 2) do
      expect(choose(rows: [row])).to include(prompt_too_small: true, signatures: [], unresolved_traces: [], new_evidence_count: 0)
      expect(choose(rows: [private_row])).not_to have_key(:prompt_too_small)
      expect(choose(rows: [])).not_to have_key(:prompt_too_small)
      expect(choose(rows: [row], previous: [{ signatures: [Digest::SHA256.hexdigest('pending')] }])).not_to have_key(:prompt_too_small)
    end
    with_policy(prompt_bytes: 1) { expect(choose(rows: [])).to include(prompt_too_small: true) }
  end

  it 'reserves the selected sample before sharing remaining room between proposals and earlier dreams' do
    evidence = %w[first second].map { |text| { kind: :episodic, evidence: text } }
    base = { evidence: evidence, partner_context: ['goal: retained'] }
    proposal = { type: :curious, proposal: { description: 'repeat the check' } }
    expected = base.merge(proposed_checks: [proposal], previous_narrations: ['latest'])
    groups = base.merge(proposed_checks: [proposal, proposal], previous_narrations: %w[older latest])
    expect(described_class.pack(groups: groups, budget: Legion::JSON.dump(expected).bytesize)).to eq(expected)
    expect(groups[:previous_narrations]).to eq(%w[older latest])
    expect(described_class.pack(groups: groups, budget: nil)).to eq(groups)
    expect(described_class.pack(groups: groups, budget: 1)).to be_nil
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
    include_context 'dream inference'

    around do |example|
      Dir.mktmpdir('dream') do |dir|
        @directory = dir
        policy = { journal_directory: dir, context: { trace_limit: 2, history_limit: 1 } }
        Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: policy } } }) { example.run }
      end
    end

    before do
      allow(llm).to receive(:chat) do |message:, caller:, system:, tools:, tool_choice:, debate:, tokens:, **options|
        expect(options.slice(:provider, :instance, :model, :tier).compact).to be_empty
        expect(system).to include('Earlier narrations')
        expect(tokens).to eq(max: 32_768)
        expect(tools).to be_empty
        expect(tool_choice).to eq(mode: :none)
        expect(debate).to be(false)
        op = caller[:operation]
        prompts << [op, Legion::JSON.load(message.lines.last)]
        reply = op == :synthesize_agenda ? 'ITEM: curious | 0.6 | Compare the two readings' : "Reflection #{prompts.length}"
        dream_response(content: reply)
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

    it 'records a repeated reflection once, keeps both observations and compacts without another agenda' do
      earlier = '¿Qué lector falló?'
      summary = 'CHECK | Comparar las fechas.'
      fresh = 'La fecha del archivo cambió.'
      replies = ['ITEM: curious | 0.6 | Revisar el lector.', earlier, 'ITEM: curious | 0.7 | Revisar la fecha.', earlier,
                 summary, 'ITEM: curious | 0.8 | Examinar el archivo.', fresh]
      allow(llm).to receive(:chat) do |message:, caller:, **|
        prompts << [caller[:operation], Legion::JSON.load(message.lines.last)]
        dream_response(content: replies.shift)
      end
      scope = journal.scope(partition: store.partition_id)
      observations = ['El lector anterior falló.', 'El lector nuevo también falló.']
      observations.each do |observation|
        seed(payload: observation)
        expect(fresh_client.execute_dream_cycle[:status]).to eq(:completed)
      end
      history = journal.recent(scope: scope)
      expect(history.map { |entry| entry[:narrative] }).to eq([earlier, nil])
      expect(history.flat_map { |entry| entry[:signatures] }.uniq.size).to eq(2)
      notice = File.read(Dir.glob(File.join(@directory, 'dream-*.md')).max)
      expect(notice).to include('repeated a recent reflection', observations.last)
      expect(notice).not_to include(earlier)

      seed(payload: observations.last)
      count = store.all_traces.size
      expect(fresh_client.execute_dream_cycle.dig(:phases, :compaction)).to eq(status: :compacted, batches: 1, inputs: 3, summaries: 1)
      expect(fresh_client.execute_dream_cycle[:status]).to eq(:current)
      expect(store.all_traces.size).to eq(count)
      expect(prompts.last.last).to contain_exactly(earlier, 'Revisar el lector.', 'Revisar la fecha.')

      seed(payload: 'El archivo tiene otra fecha.')
      expect(fresh_client.execute_dream_cycle[:status]).to eq(:completed)
      expect(prompts.map(&:first)).to eq((%i[synthesize_agenda narrate_journal] * 2) + %i[compact_dreams synthesize_agenda narrate_journal])
      expect(prompts.last(2).map(&:last)).to all(include(previous_narrations: [earlier], previous_summaries: [summary]))
      expect(journal.recent(scope: scope).last[:narrative]).to eq(fresh)
    end

    it 'compares omitted complete reflections locally and never includes their signatures in either prompt' do
      scope = journal.scope(partition: store.partition_id)
      earlier = '¿Qué lector falló? ' * 200
      journal.write_entry(results: {}, phase_data: { journal_scope: scope, journal_narrative: earlier.strip })
      seed(payload: 'New observation')
      allow(llm).to receive(:chat) do |message:, caller:, **|
        prompts << [caller[:operation], Legion::JSON.load(message.lines.last)]
        dream_response(content: caller[:operation] == :synthesize_agenda ? 'ITEM: curious | 0.6 | Check the reader.' : earlier)
      end
      with_policy(prompt_bytes: 240) { expect(fresh_client.execute_dream_cycle[:status]).to eq(:completed) }
      expect(prompts.map(&:first)).to eq(%i[synthesize_agenda narrate_journal])
      expect(Legion::JSON.dump(prompts)).not_to include('previous_narrations', 'narration_signatures', Digest::SHA256.hexdigest(earlier.strip))
      expect(journal.recent(scope: scope).map { |entry| entry[:narrative] }).to eq([earlier.strip, nil])
    end

    it 'keeps a new reflection that matches only a clipped prefix or another partition' do
      scope = journal.scope(partition: store.partition_id)
      other = journal.scope(partition: 'other')
      prefix = '結果を照合する。'
      journal.write_entry(results: {}, phase_data: { journal_scope: scope, journal_narrative: "#{prefix}日付も調べる。" })
      journal.write_entry(results: {}, phase_data: { journal_scope: other, journal_narrative: prefix })
      seed(payload: '新しい結果。')
      enhancer = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer
      allow(enhancer).to receive(:narrate_journal).and_return(prefix)
      with_policy(history_bytes: prefix.bytesize) { expect(fresh_client.execute_dream_cycle[:status]).to eq(:completed) }
      expect(prompts.first.last[:previous_narrations]).to eq([prefix])
      expect(journal.recent(scope: scope).last[:narrative]).to eq(prefix)
    end

    it 'uses distinct summaries from older files in both prompts without rewriting the originals' do
      scope = journal.scope(partition: store.partition_id)
      older = File.join(@directory, "compact-#{scope}-20260101_000000_000000-#{'a' * 64}.md")
      newer = File.join(@directory, "compact-#{scope}-20260102_000000_000000-#{'b' * 64}.md")
      original = "- CHECK | Compare readers.\n- QUESTION|What changed?\n- CHECK | Check the cache.\n"
      latest = "- UNKNOWN | Ignore.\n- CHECK|Compare readers.\n- CHECK  | Compare readers.\n- CONFLICT |\n- CONFLICT\t|Different dates.\n"
      File.write(older, original)
      File.write(newer, latest)
      seed(payload: 'The old reader failed.')
      expect(fresh_client.execute_dream_cycle[:status]).to eq(:completed)
      expect(prompts.map(&:first)).to eq(%i[synthesize_agenda narrate_journal])
      summaries = ['CHECK | Compare readers.', 'CONFLICT | Different dates.', 'QUESTION | What changed?']
      expect(prompts.map(&:last)).to all(include(previous_summaries: summaries))
      expect(File.read(older)).to eq(original)
      expect(File.read(newer)).to eq(latest)
    end

    it 'delivers all 64 observations intact across fresh clients when their combined JSON exceeds the budget' do
      content = "界\"\n" * 4000
      notes = Array.new(64) { |i| "record #{i} #{content}end #{i}" }
      notes.each { |note| seed(payload: note) }
      with_policy(trace_limit: 64, history_limit: 12) do
        3.times { expect(fresh_client.execute_dream_cycle).to include(success: true, status: :completed) }
      end

      expect(prompts.map(&:first)).to eq(%i[synthesize_agenda narrate_journal] * 3)
      batches = prompts.each_slice(2).map do |(_, agenda), (_, journal_data)|
        expect(agenda[:evidence].map { |row| row[:source_key] }).to eq(Array.new(agenda[:evidence].size) { |index| "s#{index + 1}" })
        expect(agenda[:evidence].map { |row| row.except(:source_key) }).to eq(journal_data[:evidence])
        expect([agenda, journal_data].map { |data| Legion::JSON.dump(data).bytesize }).to all(be <= 860_000)
        agenda[:evidence].map { |row| Digest::SHA256.hexdigest(row.fetch(:evidence)) }
      end
      expect(batches.map(&:size)).to eq([30, 30, 4])
      expect(batches.flatten).to match_array(notes.map { |note| Digest::SHA256.hexdigest(note) })
    end

    it 'honors a configured JSON ceiling without splitting an observation or reversing prior dreams' do
      enhancer = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer
      evidence = [{ content_payload: '日' * 200 }, { content_payload: 'read "two"' }]
      data = { evidence: evidence, previous_narrations: %w[older newer] }
      with_policy(prompt_bytes: 160) { enhancer.narrate_journal(results: {}, phase_data: data) }
      expect(prompts.last.last).to include(previous_narrations: %w[older newer], evidence: [{ kind: nil, evidence: 'read "two"' }])
      expect(Legion::JSON.dump(prompts.last.last).bytesize).to be <= 160
    end

    it 'propagates an unserved agenda without committing traces or marking the selection as reviewed' do
      seed(payload: 'Review the whole migration report')
      error = Legion::LLM::LLMError.new('no offering can admit this request')
      allow(llm).to receive(:chat).and_raise(error)
      2.times do
        expect { fresh_client.execute_dream_cycle }.to(raise_error { |raised| expect(raised).to equal(error) })
      end
      expect(llm).to have_received(:chat).twice
      expect(store.all_traces.size).to eq(1)
      expect(Dir.children(@directory)).to be_empty
      allow(llm).to receive(:chat) do |message:, caller:, **|
        prompts << [caller[:operation], Legion::JSON.load(message.lines.last)]
        dream_response(content: 'A valid reflection.')
      end
      fresh_client.execute_dream_cycle
      expect(prompts.map(&:first)).to eq(%i[synthesize_agenda narrate_journal])
      expect(prompts.last.last[:evidence].first[:evidence]).to eq('Review the whole migration report')
    end

    it 'leaves the original agenda and journal alone on a rejected narration and commits once on retry' do
      seed(payload: 'Check the response contract')
      client = fresh_client
      client.dream_store.add_agenda_item(type: :curious, content: { topic: 'prior question' }, weight: 0.8)
      prior = client.dream_store.agenda.dup
      failure = Timeout::Error.new('journal timed out')
      attempts = 0
      allow(llm).to receive(:chat) do |caller:, **|
        attempts += 1
        raise failure if attempts == 2

        text = caller[:operation] == :synthesize_agenda ? 'ITEM: curious | 0.6 | Check the result' : 'The check is still pending.'
        dream_response(content: text)
      end
      expect { client.execute_dream_cycle }.to(raise_error { |raised| expect(raised).to equal(failure) })
      expect(client.dream_store.agenda).to eq(prior)
      expect(store.count).to eq(1)
      expect(Dir.children(@directory)).to be_empty
      expect(client.execute_dream_cycle).to include(success: true, status: :completed)
      expect(store.count).to eq(3)
      expect(client.dream_store.agenda).to be_empty
      expect(Dir.glob(File.join(@directory, 'dream-*.md')).length).to eq(1)
      expect(attempts).to eq(4)
    end

    [:error, :max_tokens, :content_filter, :tool_use, nil].each do |reason|
      it "defers the agenda and journal on #{reason.inspect} and commits once on a completed retry" do
        seed(payload: 'Confirm the failing step')
        agenda = dream_response(content: 'ITEM: curious | 0.5 | Verify the change.', reason: :stop_sequence)
        replies = [
          dream_response(content: 'ITEM: curious | 0.5 | Partial check', reason: reason),
          agenda, dream_response(content: 'Partial reflection', reason: reason),
          agenda, dream_response(content: 'A complete reflection.', reason: :stop_sequence)
        ]
        allow(llm).to receive(:chat) do |caller:, **|
          prompts << caller[:operation]
          replies.shift
        end
        2.times do
          expect(fresh_client.execute_dream_cycle).to include(success: false, status: :deferred)
          expect(store.count).to eq(1)
          expect(Dir.children(@directory)).to be_empty
        end
        expect(fresh_client.execute_dream_cycle).to include(success: true, status: :completed)
        expect(prompts).to eq(%i[synthesize_agenda synthesize_agenda narrate_journal synthesize_agenda narrate_journal])
        checks = store.all_traces.select { |row| row[:trace_type] == :semantic }
        expect(checks.map { |row| row.dig(:content_payload, :description) }).to eq(['Verify the change.'])
        entries = journal.recent(scope: journal.scope(partition: store.partition_id))
        expect(entries).to contain_exactly(include(narrative: 'A complete reflection.'))
      end
    end

    it 'does not turn an empty journal response into reviewed evidence' do
      seed(payload: 'Confirm the failing step')
      allow(llm).to receive(:chat).and_return(dream_response(content: 'ITEM: curious | 0.5 | Find the step'), dream_response(content: ''))
      expect(fresh_client.execute_dream_cycle).to include(success: false, status: :deferred, reason: :empty_journal)
      expect(store.count).to eq(1)
      expect(Dir.children(@directory)).to be_empty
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
          dream_response(content: 'ITEM: curious | 0.8 | Repeat the read')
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
      allow(llm).to receive(:chat).and_return(dream_response(content: 'A fresh reflection'))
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
      expect(first[:evidence].map { |row| row.except(:source_key) }).to eq(narration[:evidence])
      expect(first[:evidence] & next_agenda[:evidence]).to be_empty
      expect(next_agenda[:evidence].map { |row| row.except(:source_key) }).to eq(next_narration[:evidence])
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
