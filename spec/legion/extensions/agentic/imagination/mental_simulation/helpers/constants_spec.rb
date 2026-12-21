# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Imagination::MentalSimulation::Helpers::Constants do
  describe 'SIMULATION_STATES' do
    it 'is frozen' do
      expect(described_class::SIMULATION_STATES).to be_frozen
    end

    it 'contains expected states' do
      expect(described_class::SIMULATION_STATES).to include(:pending, :running, :completed, :failed, :aborted)
    end
  end

  describe 'STEP_OUTCOMES' do
    it 'is frozen' do
      expect(described_class::STEP_OUTCOMES).to be_frozen
    end

    it 'contains expected outcomes' do
      expect(described_class::STEP_OUTCOMES).to include(:success, :partial_success, :failure, :unknown)
    end
  end

  describe 'CONFIDENCE_LABELS' do
    it 'labels 0.9 as very_confident' do
      match = described_class::CONFIDENCE_LABELS.find { |r, _| r.cover?(0.9) }&.last
      expect(match).to eq(:very_confident)
    end

    it 'labels 0.7 as confident' do
      match = described_class::CONFIDENCE_LABELS.find { |r, _| r.cover?(0.7) }&.last
      expect(match).to eq(:confident)
    end

    it 'labels 0.5 as uncertain' do
      match = described_class::CONFIDENCE_LABELS.find { |r, _| r.cover?(0.5) }&.last
      expect(match).to eq(:uncertain)
    end

    it 'labels 0.3 as doubtful' do
      match = described_class::CONFIDENCE_LABELS.find { |r, _| r.cover?(0.3) }&.last
      expect(match).to eq(:doubtful)
    end

    it 'labels 0.1 as very_doubtful' do
      match = described_class::CONFIDENCE_LABELS.find { |r, _| r.cover?(0.1) }&.last
      expect(match).to eq(:very_doubtful)
    end
  end

  describe 'RISK_LABELS' do
    it 'labels 0.9 as critical' do
      match = described_class::RISK_LABELS.find { |r, _| r.cover?(0.9) }&.last
      expect(match).to eq(:critical)
    end

    it 'labels 0.7 as high' do
      match = described_class::RISK_LABELS.find { |r, _| r.cover?(0.7) }&.last
      expect(match).to eq(:high)
    end

    it 'labels 0.5 as moderate' do
      match = described_class::RISK_LABELS.find { |r, _| r.cover?(0.5) }&.last
      expect(match).to eq(:moderate)
    end

    it 'labels 0.3 as low' do
      match = described_class::RISK_LABELS.find { |r, _| r.cover?(0.3) }&.last
      expect(match).to eq(:low)
    end

    it 'labels 0.1 as negligible' do
      match = described_class::RISK_LABELS.find { |r, _| r.cover?(0.1) }&.last
      expect(match).to eq(:negligible)
    end
  end

  describe 'simulation defaults' do
    let(:simulation) { Legion::Extensions::Agentic::Imagination.settings[:mental_simulation] }

    it 'keeps the simulation, step and history limits' do
      expect(simulation).to include(max_simulations: 100, max_steps_per_sim: 50, max_history: 500, report_limit: 5)
    end

    it 'defines the initial step values' do
      expect(simulation).to include(default_confidence: 0.5, default_risk: 0.1, default_predicted_outcome: :success)
    end

    it 'defines the completion and abort thresholds' do
      expect(simulation).to include(min_confidence: 0.5, risk_threshold: 0.6, abort_confidence: 0.7)
    end
  end
end
