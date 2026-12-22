# frozen_string_literal: true

require 'legion/extensions/agentic/imagination/dream/actors/dream_cycle'

RSpec.describe Legion::Extensions::Agentic::Imagination::Dream::Actor::DreamCycle do
  subject(:actor) { described_class.allocate }

  it 'tracks the scheduled cycle through Runner without starting a relationship chain' do
    expect(actor.use_runner?).to be(true)
    expect(actor.generate_task?).to be(true)
    expect(actor.check_subtask?).to be(false)
    expect(actor.runner_class).to be(Legion::Extensions::Agentic::Imagination::Dream::Runners::DreamCycle)
    expect(actor.function).to eq(:execute_dream_cycle)
  end

  it 'returns a failed result to Runner when shutdown defers a scheduled task' do
    Legion::Settings.with_overlay(client: { shutting_down: true }) do
      result = actor.runner_class.public_send(actor.function, task_id: 42)
      expect(result).to include(success: false, status: :deferred, reason: :shutting_down)
    end
  end

  it 'waits for the configured interval before the first run' do
    expect(actor.run_now?).to be(false)
    expect(actor.time).to eq(300)
  end
end
