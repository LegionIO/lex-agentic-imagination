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

require 'legion/extensions/agentic/imagination/time_travel/actors/maintenance'

RSpec.describe Legion::Extensions::Agentic::Imagination::TimeTravel::Actor::Maintenance do
  subject(:actor) { described_class.new }

  it 'loads the runner named by the file and invokes its maintenance operation' do
    runners = Legion::Extensions::Agentic::Imagination::TimeTravel::Runners
    expect(actor.runner_class).to eq(runners.const_get(:MentalTimeTravel, false))
    expect(Object.new.extend(actor.runner_class).public_send(actor.runner_function)).to include(success: true)
  end

  it { expect(actor.runner_function).to eq('update_mental_time_travel') }
  it { expect(actor.time).to eq(60) }
  it { expect(actor.use_runner?).to be false }
  it { expect(actor.check_subtask?).to be false }
  it { expect(actor.generate_task?).to be false }
end
