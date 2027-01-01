# frozen_string_literal: true

require_relative 'dream_responses'

RSpec.describe Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer, :isolated_dream_journal do
  include_context 'dream inference'

  let(:client) { Legion::Extensions::Agentic::Imagination::Dream::Client.new }

  describe 'source citations' do
    let(:roots) { [%w[observation original-a revision-1], %w[observation original-b revision-1]] }
    let(:observations) do
      [{ trace_id: 'a', trace_type: :episodic, content_payload: 'First observation' },
       { trace_id: 'b', trace_type: :episodic, content_payload: 'Second observation' }]
    end
    let(:occurrences) do
      observations.each_with_index.map do |trace, index|
        { field: :observations, text: trace[:content_payload], trace_ids: [trace[:trace_id]], basis: [roots[index]] }
      end
    end

    it 'keeps original roots local and attaches only a fully cited existing path' do
      walk = { path: %w[a b], novelty_score: 0.9, source_occurrences: occurrences }
      omitted = walk.merge(path: %w[a missing b])
      stale = walk.merge(source_occurrences: [occurrences.first.merge(basis: [%w[observation original-a revision-2]]), occurrences.last])
      expect(llm).to receive(:chat).once do |message:, **|
        payload = Legion::JSON.load(message.lines.last)
        expect(payload[:evidence]).to eq([{ kind: 'episodic', evidence: 'First observation', source_key: 's1' },
                                          { kind: 'episodic', evidence: 'Second observation', source_key: 's2' }])
        expect(payload).not_to have_key(:walk_results)
        expect(Legion::JSON.dump(payload)).not_to include('original-a', 'trace_ids', 'basis', 'path')
        dream_response(content: "ITEM: curious | 0.8 | Compare observations | SOURCES: s2,s1,s1\n" \
                                "ITEM: unresolved | 0.4 | Recheck the first | SOURCES: s1\n" \
                                'ITEM: surfacing | 0.5 | Examine the conflict | SOURCES: s3')
      end
      conflict = { domain: 'work', resolution: :unresolvable, reasoning: 'The observations differ', source_occurrences: occurrences }
      items = described_class.synthesize_agenda(unresolved_traces: [], contradictions: [conflict], walk_results: [walk, omitted, stale], entropy: {},
                                                context: { evidence: observations, source_occurrences: occurrences })
      expect(items.first[:content]).to include(description: 'Compare observations', interpretation: true, source: :llm,
                                               source_trace_ids: %w[a b], basis: roots, source_paths: [%w[a b]])
      expect(items[1][:content]).to include(source_trace_ids: ['a'], basis: [roots.first], source_paths: [])
      expect(items.last[:content]).to include(source_trace_ids: %w[a b], basis: roots, source_paths: [])
    end

    it 'withholds forged or malformed citations and keeps legacy ideas unsupported' do
      sources = { 's1' => { trace_ids: ['a'], basis: [roots.first], occurrences: occurrences.first(1) } }
      text = <<~ITEMS
        ITEM: curious | 0.6 | Legacy idea
        ITEM: curious | 0.6 | Unknown | SOURCES: s9
        ITEM: curious | 0.6 | Mixed | SOURCES: s1,s9
        ITEM: curious | 0.6 | Malformed | SOURCES: s1,,s1
        ITEM: curious | 0.6 | Duplicate | SOURCES: s1,s1
      ITEMS
      items = described_class.parse_agenda_response(text, limit: 10, source_table: sources)
      items.first(4).each do |item|
        expect(item[:content]).to include(interpretation: true, source_trace_ids: [], source_paths: [])
        expect(item[:content]).not_to have_key(:basis)
        expect(item.dig(:content, :description)).not_to include('SOURCES:')
      end
      expect(items.last[:content]).to include(source_trace_ids: ['a'], basis: [roots.first])
    end

    it 'does not truncate seven roots into complete support' do
      sources = 7.times.to_h do |index|
        basis = [['observation', "original-#{index}", 'revision-1']]
        occurrence = { field: :observations, text: "Observation #{index}", trace_ids: [index.to_s], basis: basis }
        ["s#{index + 1}", { trace_ids: [index.to_s], basis: basis, occurrences: [occurrence] }]
      end
      item = described_class.parse_agenda_response("ITEM: curious | 0.6 | Compare | SOURCES: #{sources.keys.join(',')}",
                                                   limit: 1, source_table: sources).first
      expect(item[:content]).not_to have_key(:basis)
      expect(item.dig(:content, :source_paths)).to eq([])
      stored = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Agenda.to_semantic_traces(agenda_items: [item]).first
      expect(stored[:origin]).to eq(:derived_summary)
      expect(stored[:content_payload]).not_to have_key(:basis)
    end

    it 'assigns labels only to whole admitted rows within the encoded projection budget' do
      expected = { evidence: [{ kind: :episodic, evidence: 'Small observation', source_key: 's1' }] }
      rows = [{ trace_id: 'omitted', trace_type: :episodic, content_payload: 'oversized ' * 1000 },
              { trace_id: 'admitted', trace_type: :episodic, content_payload: 'Small observation' }]
      table = {}
      budget = Legion::JSON.dump(expected).bytesize
      Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { context: { prompt_bytes: budget } } } } }) do
        payload = described_class.prompt_data(data: { evidence: rows }, source_table: table)
        expect(payload.bytesize).to be <= budget
        expect(Legion::JSON.load(payload)).to eq(Legion::JSON.load(Legion::JSON.dump(expected)))
      end
      expect(table.keys).to eq(['s1'])
      expect(table.fetch('s1')[:trace_ids]).to eq(['admitted'])
    end
  end

  describe 'native model call markers' do
    let(:agenda) { { unresolved_traces: [], contradictions: [], walk_results: [], entropy: {} } }
    let(:limits) { { max_summaries_per_batch: 2, summary_bytes: 128 } }
    let(:pair) do
      { trace_a: { trace_id: 'first', domain_tags: [:work], content_payload: '成功' },
        trace_b: { trace_id: 'second', domain_tags: [:work], content_payload: '失敗' }, strategy: :recency_weighted }
    end

    context 'when dispatched' do
      let(:markers) { [] }

      before do
        expect(described_class.log).to(receive(:unknown).once.ordered { |message| markers << message })
        expect(llm).to receive(:chat).once.ordered do |message:, caller:, system:, **|
          prefix = "action=gaia_llm_call source=lex-agentic-imagination operation=#{caller[:operation]} api=chat " \
                   "input_bytes=#{message.bytesize} system_bytes=#{system.bytesize} "
          expect(markers.fetch(0)).to start_with(prefix)
          dream_response(content: 'CHECK | Compare results.')
        end
      end

      it 'identifies the two traces being compared' do
        described_class.resolve_contradiction(**pair)
        expect(markers.first).to include('trace_a_id=first trace_b_id=second strategy=recency_weighted')
      end

      it 'reports the agenda candidate count and available slots' do
        context = { evidence: [{ trace_type: :episodic, content_payload: '結果' }] }
        described_class.synthesize_agenda(**agenda, context: context, limit: 3)
        expect(markers.first).to include('evidence_candidates=1 contradictions=0 item_limit=3')
      end

      it 'reports the context supplied for the journal' do
        described_class.narrate_journal(results: {}, phase_data: { previous_narrations: ['昨日の結果'] })
        expect(markers.first).to include('agenda_items=0 previous_narrations=1')
      end

      it 'reports the number of sources in the compaction batch' do
        rejections = []
        described_class.compact(sources: %w[観察 結果], limits: limits) { |reason| rejections << reason }
        expect(markers.first).to include('operation=compact_dreams', 'sources=2')
        expect(rejections).to be_empty
      end
    end

    it 'stays silent on every path when the service is unavailable' do
      allow(llm).to receive(:started?).and_return(false)
      expect(described_class.log).not_to receive(:unknown)
      expect(llm).not_to receive(:chat)
      expect(described_class.resolve_contradiction(**pair)).to be_nil
      expect(described_class.synthesize_agenda(**agenda)).to eq(:deferred)
      expect(described_class.narrate_journal(results: {}, phase_data: {})).to be_nil
      expect(described_class.compact(sources: ['note'], limits: limits)).to be_nil
    end

    it 'stays silent for an excluded pair, a full agenda and an oversized batch' do
      expect(described_class.log).not_to receive(:unknown)
      expect(llm).not_to receive(:chat)
      pair[:trace_a][:domain_tags] << 'owner:other'
      expect(described_class.resolve_contradiction(**pair)).to be_nil
      expect(described_class.synthesize_agenda(**agenda, limit: 0)).to be_nil
      dispositions = []
      callback = ->(**result) { dispositions << result }
      expect(described_class.compact(sources: ['note'], limits: limits.merge(prompt_bytes: 1), on_disposition: callback)).to be_nil
      expect(dispositions).to eq([{ submitted: false }])
    end
  end

  it 'reports the selected categories and actual prompt bytes while retaining the complete model input' do
    lines = []
    allow(described_class.log).to receive(:debug) { |&event| lines << event.call }
    reply = 'Review the validation'
    input = '選択した証拠'
    payload = { evidence: [{ trace_type: :episodic, content_payload: input }], previous_narrations: ['Previous check'] }
    bytes = nil
    allow(llm).to receive(:chat) do |message:, **|
      bytes = message.bytesize
      expect(Legion::JSON.load(message.lines.last).dig(:evidence, 0, :evidence)).to eq(input)
      dream_response(content: reply)
    end
    expect(described_class.narrate_journal(results: {}, phase_data: payload)).to eq(reply)
    expect(lines).to include(a_string_including('action=dream_prompt', 'evidence_categories=', 'episodic', 'previous_narrations', 'data_bytes='))
    expect(lines).to include(a_string_including("action=narrate_journal status=dispatch prompt_bytes=#{bytes} ", 'system_bytes='))
    expect(lines).to include(a_string_matching(/action=narrate_journal status=completed response_bytes=#{reply.bytesize} elapsed_ms=\d+/))
    expect(lines.join).not_to include(input)
  end

  it 'warns when a partial reflection is rejected and propagates a failed model call' do
    warnings = []
    allow(described_class.log).to receive(:warn) { |&event| warnings << event.call }
    allow(llm).to receive(:chat).and_return(dream_response(content: 'unfinished', reason: :max_tokens))
    expect(described_class.narrate_journal(results: {}, phase_data: {})).to be_nil
    expect(warnings).to include(a_string_including('action=narrate_journal status=rejected', 'elapsed_ms='))
    failure = IOError.new('unavailable')
    allow(llm).to receive(:chat).and_raise(failure)
    expect { described_class.narrate_journal(results: {}, phase_data: {}) }.to(raise_error { |error| expect(error).to equal(failure) })
    expect(warnings).to include(a_string_including('action=narrate_journal status=failed error_class=IOError'))
  end

  it 'turns a normal chat response into a stored agenda item' do
    expect(llm).to receive(:chat).with(
      hash_including(message: a_string_including('ITEM:'), system: described_class::DREAM_SYSTEM_PROMPT,
                     caller: hash_including(extension: 'lex-agentic-imagination', mode: :dream),
                     debate: false)
    ).and_return(dream_response(content: 'ITEM: curious | 0.7 | Compare two observations'))
    expect(client.phase_agenda_formation).to eq(agenda_items: 1)
    expect(client.dream_store.agenda.first).to include(
      type: :curious, weight: 0.7,
      content: { description: 'Compare two observations', source: :llm, interpretation: true, source_trace_ids: [], source_paths: [] }
    )
  end

  it 'preserves large agenda and journal inputs while bounding only the generated reply' do
    evidence = 'one ' * 205_000
    context = { evidence: [{ trace_type: :episodic, content_payload: evidence }], previous_narrations: ['Earlier finding'] }
    calls = []
    allow(llm).to receive(:chat) do |message:, caller:, tokens:, **options|
      expect(options.slice(:provider, :instance, :model, :tier).compact).to be_empty
      data = Legion::JSON.load(message.lines.last)
      expect(data[:evidence].first[:evidence]).to eq(evidence)
      expect(data[:previous_narrations]).to eq(context[:previous_narrations])
      calls << [caller[:operation], tokens[:max]]
      dream_response(content: 'ITEM: curious | 0.7 | Verify the finding')
    end
    Legion::Settings.with_overlay(llm: { max_output_tokens: 64_000 }) do
      described_class.synthesize_agenda(unresolved_traces: [], contradictions: [], walk_results: [], entropy: {}, context: context)
      described_class.narrate_journal(results: {}, phase_data: context)
    end
    expect(calls).to eq([[:synthesize_agenda, 32_768], [:narrate_journal, 32_768]])
  end

  it 'honors a smaller host limit, live overrides and an unset dream output limit' do
    calls = []
    allow(llm).to receive(:chat) do |**options|
      calls << options.dig(:tokens, :max)
      dream_response(content: 'A reflection')
    end
    [1024, 8192, nil].each do |limit|
      settings = { agentic: { imagination: { dream: { context: { max_output_tokens: limit } } } } }
      Legion::Settings.with_overlay(extensions: settings, llm: { max_output_tokens: 4096 }) do
        described_class.narrate_journal(results: {}, phase_data: {})
      end
    end
    expect(calls).to eq([1024, 4096, nil])
  end

  it 'rejects a nonpositive dream output limit before dispatch' do
    expect(described_class.log).not_to receive(:unknown)
    expect(llm).not_to receive(:chat)
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { context: { max_output_tokens: 0 } } } } }) do
      expect { described_class.narrate_journal(results: {}, phase_data: {}) }.to raise_error(ArgumentError, /max_output_tokens/)
    end
  end

  it 'keeps weighted suggestions without a prefix or first delimiter and discards unrelated lines' do
    text = <<~AGENDA
      unresolved 0.9 | Check the original evidence.
      surfacing 0.85 | Compare the release dates.
      - curious | 0.5 | ¿Qué ha cambiado?
      invented 0.8 | Not an agenda category.
      architectural_gap 0.8 | Reserved for the growth extension.
      corrective 0.3 |
      Quoted ITEM: curious | 0.1 | Something in a paragraph.
    AGENDA
    allow(llm).to receive(:chat).and_return(dream_response(content: text))
    items = described_class.synthesize_agenda(unresolved_traces: [], contradictions: [], walk_results: [], entropy: {})
    expect(items.map { |item| item.values_at(:type, :weight) }).to eq([[:unresolved, 0.9], [:surfacing, 0.85], [:curious, 0.5]])
    expect(items.last.dig(:content, :description)).to eq('¿Qué ha cambiado?')
  end

  it 'keeps architecture findings reserved for Mind Growth' do
    allow(llm).to receive(:chat).and_return(dream_response(content: 'ITEM: architectural_gap | 0.9 | Model suggestion'))
    items = described_class.synthesize_agenda(unresolved_traces: [], contradictions: [], walk_results: [], entropy: {})
    expect(items.first[:type]).to eq(:unresolved)
  end

  it 'uses the same response contract for contradictions and journal narration' do
    allow(llm).to receive(:chat).and_return(
      dream_response(content: "VERDICT: WINNER_B\nREASONING: Stronger evidence"),
      dream_response(content: 'Updated the agenda.')
    )
    first = { trace_id: 'older', domain_tags: [:work], content_payload: 'The old reader passed.' }
    second = { trace_id: 'newer', domain_tags: [:work], content_payload: 'The old reader failed.' }
    expect(described_class.resolve_contradiction(trace_a: first, trace_b: second, strategy: :recency_weighted, task_id: 1))
      .to include(winner_id: 'newer', loser_id: 'older')
    expect(described_class.narrate_journal(results: {}, phase_data: {}, task_id: 1)).to eq('Updated the agenda.')
  end

  it 'requires a completed assistant response without pending client tools or malformed text' do
    complete = dream_response(content: 'An unfinished note')
    tool = Legion::Extensions::Llm::Canonical::ToolCall.build(name: 'sample', source: :client)
    invalid = "\xFF".dup.force_encoding('UTF-8')
    [nil, complete.to_h, complete.with(stop: nil), complete.with(stop: {}), complete.with(stop: { reason: :pause_turn }),
     complete.with(tools: [tool]), complete.with(message: { role: :user, content: 'A question' }),
     dream_response(content: invalid)].each do |response|
      allow(llm).to receive(:chat).and_return(response)
      expect(described_class.narrate_journal(results: {}, phase_data: {})).to be_nil
    end
  end

  it 'accepts a completed registered tool round without granting it observation lineage' do
    tool = Legion::Extensions::Llm::Canonical::ToolCall.build(name: 'sample', source: :registry,
                                                              result: { status: :success, content: 'Unverified tool result' })
    expect(llm).to receive(:chat) do |**options|
      expect(options).not_to have_key(:tools)
      expect(options).not_to have_key(:tool_choice)
      dream_response(content: 'ITEM: curious | 0.6 | Check the tool result').with(tools: [tool])
    end
    items = described_class.synthesize_agenda(unresolved_traces: [], contradictions: [], walk_results: [], entropy: {})
    expect(items.first[:content]).to include(source_trace_ids: [], source_paths: [], interpretation: true)
    expect(items.first[:content]).not_to have_key(:basis)
  end

  it 'does not use a partial contradiction verdict as a decision' do
    first = { trace_id: 'older', domain_tags: [:work], content_payload: 'The old reader passed.' }
    second = { trace_id: 'newer', domain_tags: [:work], content_payload: 'The old reader failed.' }
    allow(llm).to receive(:chat).and_return(dream_response(content: 'VERDICT: WINNER_A', reason: :max_tokens))
    expect(described_class.resolve_contradiction(trace_a: first, trace_b: second, strategy: :recency_weighted)).to be_nil
  end

  it 'compares both full projected observations without exposing metadata or private traces' do
    common = 'The reader test against the release candidate. ' * 320
    first = { trace_id: 'older', domain_tags: [:work], content_payload: { outcome: "#{common}passed", internal: 'hidden' } }
    second = { trace_id: 'newer', domain_tags: [:work], content_payload: { outcome: "#{common}failed" } }
    expect(llm).to receive(:chat).once do |message:, caller:, system:, debate:, **options|
      expect(options.slice(:provider, :instance, :model, :tier).compact).to be_empty
      expect(caller[:operation]).to eq(:resolve_contradiction)
      expect(system).to eq(described_class::DREAM_SYSTEM_PROMPT)
      expect(options).not_to have_key(:tools)
      expect(options).not_to have_key(:tool_choice)
      expect(debate).to be(false)
      expect(message).to include("#{common}passed", "#{common}failed")
      expect(message).not_to include('hidden')
      dream_response(content: "VERDICT: UNRESOLVABLE\nREASONING: Repeat both checks.")
    end
    resolve = -> { described_class.resolve_contradiction(trace_a: first, trace_b: second, strategy: :recency_weighted) }
    expect(resolve.call).to include(resolution: :unresolvable)
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { context: { prompt_bytes: 100 } } } } }) do
      expect(resolve.call).to be_nil
    end
    second[:domain_tags] << 'owner:two'
    expect(resolve.call).to be_nil
  end

  it 'lets the original provider failure reach the runner' do
    error = Legion::LLM::LLMError.new('provider unavailable')
    expect(described_class.log).to receive(:unknown).with(a_string_including('operation=synthesize_agenda')).once
    allow(llm).to receive(:chat).and_raise(error)
    expect(described_class).not_to receive(:handle_exception)
    expect { client.phase_agenda_formation }.to(raise_error { |raised| expect(raised).to equal(error) })
    expect(client.dream_store.agenda).to be_empty
  end

  it 'does not swallow code errors' do
    allow(llm).to receive(:chat).and_raise(NoMethodError, 'incorrect API')
    expect { client.phase_agenda_formation }.to raise_error(NoMethodError, 'incorrect API')
  end

  it 'propagates programming errors through the outer cycle and journal' do
    client.dream_store.add_agenda_item(type: :curious, content: { question: 'Will the migration replay?' }, weight: 0.8)
    allow(llm).to receive(:chat).and_raise(ArgumentError, 'incorrect arguments')
    expect { client.execute_dream_cycle }.to raise_error(ArgumentError, 'incorrect arguments')
    expect do
      Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.write_entry(results: {}, phase_data: {})
    end.to raise_error(ArgumentError, 'incorrect arguments')
  end

  it 'honors the native connection check without dispatching a request' do
    expect(llm).to receive(:started?).and_return(false)
    expect(llm).not_to receive(:chat)
    expect(described_class.available?).to be(false)
  end

  it 'requests and keeps only the slots left after existing observations' do
    client.dream_store.add_agenda_item(type: :curious, content: { topic: :existing }, weight: 0.7)
    expect(llm).to receive(:chat).with(hash_including(message: a_string_including('agenda items to 1.')))
                                 .and_return(dream_response(content: "ITEM: curious | 0.5 | first\nITEM: curious | 0.9 | second"))
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { agenda_max_items: 2 } } } }) do
      expect(client.phase_agenda_formation).to eq(agenda_items: 2)
      expect(client.dream_store.agenda.map { |item| item[:content] }).to eq(
        [{ topic: :existing }, { description: 'first', source: :llm, interpretation: true, source_trace_ids: [], source_paths: [] }]
      )
    end
  end

  it 'ignores malformed weights and does not take an empty description from the next line' do
    allow(llm).to receive(:chat).and_return(dream_response(content: "ITEM: curious | .. | bad\nITEM: curious | 0.5 |   \nNot an item"))
    expect(described_class.synthesize_agenda(unresolved_traces: [], contradictions: [], walk_results: [], entropy: {})).to be_nil
  end

  it 'allows mechanical resolution when the model returns an invalid verdict' do
    allow(llm).to receive(:chat).and_return(dream_response(content: 'VERDICT: WINNER_AB'))
    result = described_class.resolve_contradiction(trace_a: { trace_id: 'a', domain_tags: [:work], content_payload: 'A' },
                                                   trace_b: { trace_id: 'b', domain_tags: [:work], content_payload: 'B' }, strategy: :recency_weighted)
    expect(result).to be_nil
  end

  it 'retains mechanical agenda formation if the optional LLM is unavailable' do
    allow(llm).to receive(:started?).and_return(false)
    expect(llm).not_to receive(:chat)
    expect(client.phase_agenda_formation).to have_key(:agenda_items)
  end

  it 'keeps a real unresolved trace when the model returns no agenda items' do
    allow(llm).to receive(:chat).and_return(dream_response(content: 'No proposed items.'))
    trace = { trace_id: 'trace-1', trace_type: :episodic, content_payload: 'unresolved', emotional_intensity: 0.6 }
    expect(client.phase_agenda_formation(data: { unresolved_traces: [trace] })).to eq(agenda_items: 1)
    expect(client.dream_store.agenda.first.dig(:content, :trace_id)).to eq('trace-1')
  end
end
