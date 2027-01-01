# frozen_string_literal: true

require 'legion/llm/inference/response'

RSpec.shared_context 'dream inference' do
  let(:llm) { Legion::LLM }

  before { allow(llm).to receive(:started?).and_return(true) }

  def dream_response(content:, reason: :end_turn, **)
    Legion::LLM::Inference::Response.build(
      request_id: 'dream-request', conversation_id: 'dream-conversation',
      message: { role: :assistant, content: content }, stop: { reason: reason }
    )
  end
end
