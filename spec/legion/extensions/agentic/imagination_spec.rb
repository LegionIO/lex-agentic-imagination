# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Legion::Extensions::Agentic::Imagination do
  it 'keeps remote invocation and MCP tool discovery off at the extension root' do
    expect(described_class).to be_a(Legion::Extensions::Core)
    expect(described_class.remote_invocable?).to be(false)
    expect(described_class.mcp_tools?).to be(false)
  end
end
