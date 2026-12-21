# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Imagination::TimeTravel::Helpers::Constants do
  describe 'time travel defaults' do
    let(:travel) { Legion::Extensions::Agentic::Imagination.settings[:time_travel] }

    it 'keeps the original retention limits' do
      expect(travel).to include(max_journeys: 50, max_waypoints_per_journey: 20, max_history: 200, report_limit: 5)
    end

    it 'defines the initial waypoint attributes' do
      expect(travel).to include(default_vividness: 0.5, default_confidence: 0.5, default_perspective: :field, default_emotional_charge: 0.0)
    end

    it 'defines the decay and construction rates' do
      expect(travel).to include(vividness_floor: 0.1, vividness_decay: 0.015, construction_error_rate: 0.1, temporal_discount: 0.02)
    end

    it 'defines the emotional and distance thresholds' do
      expect(travel).to include(emotional_threshold: 0.5, distant_after_days: 365)
    end
  end

  it 'defines JOURNEY_TYPES as frozen array' do
    expect(described_class::JOURNEY_TYPES).to eq(%i[retrospection prospection])
    expect(described_class::JOURNEY_TYPES).to be_frozen
  end

  it 'defines JOURNEY_STATES' do
    expect(described_class::JOURNEY_STATES).to include(:planning, :traveling, :arrived, :reflecting, :completed)
    expect(described_class::JOURNEY_STATES).to be_frozen
  end

  it 'defines TEMPORAL_PERSPECTIVES' do
    expect(described_class::TEMPORAL_PERSPECTIVES).to eq(%i[observer field])
    expect(described_class::TEMPORAL_PERSPECTIVES).to be_frozen
  end

  describe 'AUTONOETIC_LABELS' do
    let(:labels) { described_class::AUTONOETIC_LABELS }

    it 'maps vivid range to :vivid_reliving' do
      matching = labels.find { |range, _| range.cover?(0.9) }
      expect(matching&.last).to eq(:vivid_reliving)
    end

    it 'maps clear range to :clear_recall' do
      matching = labels.find { |range, _| range.cover?(0.7) }
      expect(matching&.last).to eq(:clear_recall)
    end

    it 'maps mid range to :hazy' do
      matching = labels.find { |range, _| range.cover?(0.5) }
      expect(matching&.last).to eq(:hazy)
    end

    it 'maps low range to :fragmentary' do
      matching = labels.find { |range, _| range.cover?(0.3) }
      expect(matching&.last).to eq(:fragmentary)
    end

    it 'maps very low range to :semantic_only' do
      matching = labels.find { |range, _| range.cover?(0.1) }
      expect(matching&.last).to eq(:semantic_only)
    end
  end
end
