# frozen_string_literal: true

require 'legion/extensions/agentic/imagination/time_travel/actors/maintenance'

RSpec.describe Legion::Extensions::Agentic::Imagination::TimeTravel::Client do
  subject(:client) { described_class.new }

  let(:journey) { { journey_type: :retrospection, domain: 'work', destination: 'review', temporal_target: 4 } }

  it 'uses the same waypoint settings for direct and bulk additions and honors explicit zero and false' do
    overrides = {
      max_waypoints_per_journey: 2, default_vividness: 0.6, default_confidence: 0.3, default_perspective: 'observer',
      temporal_discount: 0, construction_error_rate: 1, default_emotional_charge: -0.6, emotional_threshold: 0.7, distant_after_days: 2
    }
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { time_travel: overrides } } }) do
      id = client.create_journey(**journey)[:journey_id]
      client.add_journey_waypoint(journey_id: id, description: 'first', temporal_distance: 4, constructed: false)
      client.add_journey_waypoint(journey_id: id, description: 'second', temporal_distance: 2, confidence: 0)
      expect(client.add_journey_waypoint(journey_id: id, description: 'third', temporal_distance: 1)).to eq(success: false, waypoint_count: 2)
      first, second = client.traveler.journeys.fetch(id).waypoints
      expect(first.to_h).to include(vividness: 0.6, confidence: 0.3, perspective: :observer, emotional_charge: -0.6,
                                    constructed_detail: false, emotionally_enhanced: false, distant: true)
      expect(second.to_h).to include(constructed_detail: true, confidence: 0, distant: false)
      bulk = client.prospect(domain: :work, waypoints: [{ description: 'forecast', temporal_distance: 1 }])
      expect(client.traveler.journeys.fetch(bulk[:journey_id]).waypoints.first.to_h).to include(vividness: 0.6, confidence: 0.3)
    end
  end

  it 'applies a new decay rate and floor to existing waypoints' do
    id = client.prospect(domain: :work, waypoints: [{ description: 'forecast', temporal_distance: 1, vividness: 0.5 }])[:journey_id]
    point = client.traveler.journeys.fetch(id).waypoints.first
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { time_travel: { vividness_decay: 0 } } } }) do
      client.update_mental_time_travel
      expect(point.vividness).to eq(0.5)
    end
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { time_travel: { vividness_decay: 0.4, vividness_floor: 0.25 } } } }) do
      client.update_mental_time_travel
      expect(point.vividness).to eq(0.25)
    end
  end

  it 'bounds the journey list and permits zero history, report and waypoint limits' do
    client.create_journey(**journey)
    overrides = { max_journeys: 1, max_history: 0, max_waypoints_per_journey: 0, report_limit: 0 }
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { time_travel: overrides } } }) do
      result = client.retrospect(domain: :work, waypoints: [{ description: 'one' }])
      expect(result[:waypoint_count]).to eq(0)
      expect(client.traveler.journeys.keys).to eq([result[:journey_id]])
      expect(client.complete_journey(journey_id: result[:journey_id])[:success]).to be(true)
      expect(client.traveler.history).to be_empty
      expect(client.traveler.most_vivid_journeys).to be_empty
    end
  end

  it 'declines new journeys at zero capacity' do
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: { time_travel: { max_journeys: 0 } } } }) do
      expect(client.create_journey(**journey)).to eq(success: false, error: :journeys_disabled)
      expect(client.prospect(domain: :work, waypoints: [])).to eq(success: false, error: :journeys_disabled)
      expect(client.traveler.journeys).to be_empty
    end
  end

  it 'reads the time travel interval independently from simulation maintenance' do
    actor = Legion::Extensions::Agentic::Imagination::TimeTravel::Actor::Maintenance.new
    overrides = { mental_simulation: { maintenance_interval: 170 }, time_travel: { maintenance_interval: 25 } }
    Legion::Settings.with_overlay(extensions: { agentic: { imagination: overrides } }) do
      expect(actor.time).to eq(25)
    end
    expect(actor.time).to eq(60)
  end
end
