# frozen_string_literal: true

require 'legion/extensions/agentic/imagination/mental_simulation/actors/maintenance'

RSpec.describe Legion::Extensions::Agentic::Imagination::MentalSimulation::Client do
  subject(:client) { described_class.new }

  it 'uses nested simulation settings at each call and leaves pending work alone' do
    pending = client.create_mental_simulation(label: 'pending', domain: :work)
    done = client.create_mental_simulation(label: 'done', domain: :work)
    client.run_mental_simulation(simulation_id: done[:simulation_id])
    overrides = { max_simulations: 2, max_history: 0, max_steps_per_sim: 1, default_confidence: 0.8, default_risk: 0, report_limit: 0 }
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { mental_simulation: overrides } } }) do
      id = client.create_mental_simulation(label: 'new', domain: :work)[:simulation_id]
      expect(client.assess_mental_simulation(simulation_id: pending[:simulation_id])).to include(state: :pending)
      expect(client.assess_mental_simulation(simulation_id: done[:simulation_id])).to include(error: :simulation_not_found)
      expect(client.add_simulation_step(simulation_id: id, action: 'first')).to include(added: true)
      expect(client.add_simulation_step(simulation_id: id, action: 'second')).to eq(error: :max_steps_reached, max: 1)
      expect(client.run_mental_simulation(simulation_id: id)).to include(overall_confidence: 0.8, cumulative_risk: 0.0, favorable: true)
      expect(client.mental_simulation_stats).to include(history_size: 0, total_simulations: 2)
      expect(client.riskiest_simulations_report[:count]).to eq(0)
    end
    expect(client.riskiest_simulations_report[:count]).to eq(2)
  end

  it 'respects zero capacity and preserves explicit step inputs' do
    id = client.create_mental_simulation(label: 'prior', domain: :work)[:simulation_id]
    overrides = { max_simulations: 0, max_steps_per_sim: 0 }
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { mental_simulation: overrides } } }) do
      expect(client.create_mental_simulation(label: 'new', domain: :work)).to eq(success: false, error: :max_simulations_reached, max: 0)
      expect(client.add_simulation_step(simulation_id: id, action: 'blocked')).to eq(error: :max_steps_reached, max: 0)
    end
    client.add_simulation_step(simulation_id: id, action: 'check', confidence: 0, risk: 0)
    expect(client.assess_mental_simulation(simulation_id: id)[:steps].first).to include(confidence: 0, risk: 0)
  end

  it 'declines additional work at capacity without evicting an active simulation' do
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { mental_simulation: { max_simulations: 1 } } } }) do
      active = client.create_mental_simulation(label: 'active', domain: :work)
      expect(client.create_mental_simulation(label: 'overflow', domain: :work)).to eq(success: false, error: :max_simulations_reached, max: 1)
      expect(client.assess_mental_simulation(simulation_id: active[:simulation_id])).to include(state: :pending)
    end
  end

  it 'uses the configured confidence and risk thresholds in the engine and on individual steps' do
    sim = Legion::Extensions::Agentic::Imagination::MentalSimulation::Helpers::Simulation.new(label: 'demo', domain: :work)
    step = sim.add_step(action: 'check', confidence: 0.4, risk: 0.2)
    expect(sim.run!.state).to eq(:failed)
    overrides = { min_confidence: 0.4, risk_threshold: 0.3 }
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { mental_simulation: overrides } } }) do
      expect(step).to be_favorable
      expect(sim.run!).to be_favorable
    end
    expect(sim).not_to be_favorable
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { mental_simulation: { risk_threshold: 0.1 } } } }) do
      expect(step).to be_risky
      expect(sim.run!.state).to eq(:failed)
    end
  end

  it 'reads a configured failure prediction and abort confidence from the current profile' do
    overrides = { default_predicted_outcome: 'failure', abort_confidence: 0.4 }
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { mental_simulation: overrides } } }) do
      id = client.create_mental_simulation(label: 'test', domain: :work)[:simulation_id]
      client.add_simulation_step(simulation_id: id, action: 'test')
      expect(client.run_mental_simulation(simulation_id: id)[:state]).to eq(:aborted)
    end
  end

  it 'reads the timer interval from the simulation section only' do
    actor = Legion::Extensions::Agentic::Imagination::MentalSimulation::Actor::Maintenance.new
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { mental_simulation: { maintenance_interval: 15 } } } }) do
      expect(actor.time).to eq(15)
    end
    expect(actor.time).to eq(300)
  end
end
