# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer do
  let(:client) { Legion::Extensions::Agentic::Imagination::Dream::Client.new }
  let(:llm) { Module.new }
  let(:response) { Struct.new(:message) }

  before do
    stub_const('Legion::LLM', llm)
    stub_const('Legion::LLM::LLMError', Class.new(StandardError))
    allow(llm).to receive(:started?).and_return(true)
  end

  it 'turns a normal chat response into a stored agenda item' do
    expect(llm).to receive(:chat).with(
      hash_including(message: a_string_including('ITEM:'), system: described_class::DREAM_SYSTEM_PROMPT,
                     caller: hash_including(extension: 'lex-agentic-imagination', mode: :dream),
                     tools: [], tool_choice: { mode: :none })
    ).and_return(response.new({ content: 'ITEM: curious | 0.7 | Compare two observations' }))
    expect(client.phase_agenda_formation).to eq(agenda_items: 1)
    expect(client.dream_store.agenda.first).to include(
      type: :curious, weight: 0.7, content: { description: 'Compare two observations', source: :llm }
    )
  end

  it 'keeps architecture findings reserved for Mind Growth' do
    allow(llm).to receive(:chat).and_return(response.new({ content: 'ITEM: architectural_gap | 0.9 | Model suggestion' }))
    items = described_class.synthesize_agenda(unresolved_traces: [], contradictions: [], walk_results: [], entropy: {})
    expect(items.first[:type]).to eq(:unresolved)
  end

  it 'uses the same response contract for contradictions and journal narration' do
    allow(llm).to receive(:chat).and_return(
      response.new({ content: "VERDICT: WINNER_B\nREASONING: Stronger evidence" }),
      response.new({ content: 'Updated the agenda.' })
    )
    first = { trace_id: 'older', domain_tags: [:work] }
    second = { trace_id: 'newer', domain_tags: [:work] }
    expect(described_class.resolve_contradiction(first, second, strategy: :recency_weighted))
      .to include(winner_id: 'newer', loser_id: 'older')
    expect(described_class.narrate_journal({}, {})).to eq('Updated the agenda.')
  end

  it 'reports the original provider error and allows mechanical agenda formation' do
    error = Legion::LLM::LLMError.new('provider unavailable')
    allow(llm).to receive(:chat).and_raise(error)
    expect(described_class).to receive(:handle_exception).with(error, level: :warn, operation: :synthesize_agenda).and_call_original
    expect(client.phase_agenda_formation).to have_key(:agenda_items)
  end

  it 'does not swallow code errors' do
    allow(llm).to receive(:chat).and_raise(NoMethodError, 'incorrect API')
    expect { client.phase_agenda_formation }.to raise_error(NoMethodError, 'incorrect API')
  end

  it 'retains mechanical agenda formation if the optional LLM is unavailable' do
    allow(llm).to receive(:started?).and_return(false)
    expect(llm).not_to receive(:chat)
    expect(client.phase_agenda_formation).to have_key(:agenda_items)
  end

  it 'keeps a real unresolved trace when the model returns no agenda items' do
    allow(llm).to receive(:chat).and_return(response.new({ content: 'No proposed items.' }))
    trace = { trace_id: 'trace-1', trace_type: :episodic, content_payload: 'unresolved', emotional_intensity: 0.6 }
    client.send(:phase_data)[:unresolved_traces] = [trace]
    expect(client.phase_agenda_formation).to eq(agenda_items: 1)
    expect(client.dream_store.agenda.first.dig(:content, :trace_id)).to eq('trace-1')
  end
end
