# frozen_string_literal: true

module Legion
  module Extensions
    module Actors
      class Every # rubocop:disable Lint/EmptyClass
      end
    end
  end
end
$LOADED_FEATURES << 'legion/extensions/actors/every'

require 'legion/extensions/agentic/imagination/mental_simulation/actors/maintenance'

RSpec.describe Legion::Extensions::Agentic::Imagination::MentalSimulation::Actor::Maintenance do
  subject(:actor) { described_class.new }

  it 'prunes only a terminal simulation and reports how many were removed' do
    host = Object.new.extend(actor.runner_class)
    active = host.create_mental_simulation(label: 'active', domain: :work)
    done = host.create_mental_simulation(label: 'cancelled', domain: :work)
    host.abort_mental_simulation(simulation_id: done[:simulation_id])
    expect(host.public_send(actor.runner_function)).to eq(success: true, pruned: 1)
    expect(host.public_send(actor.runner_function)).to eq(success: true, pruned: 0)
    expect(host.run_mental_simulation(simulation_id: active[:simulation_id])).to include(simulation_id: active[:simulation_id])
  end

  it { expect(actor.runner_class).to eq(Legion::Extensions::Agentic::Imagination::MentalSimulation::Runners::MentalSimulation) }
  it { expect(actor.runner_function).to eq('prune_completed') }
  it { expect(actor.time).to eq(300) }
  it { expect(actor.use_runner?).to be false }
  it { expect(actor.check_subtask?).to be false }
  it { expect(actor.generate_task?).to be false }
end
