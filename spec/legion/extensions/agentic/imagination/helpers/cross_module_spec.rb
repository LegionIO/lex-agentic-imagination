# frozen_string_literal: true

require 'spec_helper'
require 'legion/extensions/agentic/imagination/helpers/cross_module'

RSpec.describe Legion::Extensions::Agentic::Imagination::Helpers::CrossModule do
  describe '.pipeline_for' do
    it 'maps creativity to genesis' do
      expect(described_class.pipeline_for(:creativity)).to eq(:genesis)
    end

    it 'maps genesis to greenhouse' do
      expect(described_class.pipeline_for(:genesis)).to eq(:greenhouse)
    end

    it 'maps greenhouse to garden' do
      expect(described_class.pipeline_for(:greenhouse)).to eq(:garden)
    end

    it 'maps volcano to aurora' do
      expect(described_class.pipeline_for(:volcano)).to eq(:aurora)
    end

    it 'maps imagery to prospection' do
      expect(described_class.pipeline_for(:imagery)).to eq(:prospection)
    end

    it 'returns nil for unmapped sources' do
      expect(described_class.pipeline_for(:dream)).to be_nil
    end
  end

  describe '.creativity_to_genesis' do
    it 'plants the actual Idea description through the real Genesis owner' do
      engine = Legion::Extensions::Agentic::Imagination::Genesis::Helpers::GenesisEngine.new
      allow(Legion::Extensions::Agentic::Imagination::Genesis::Runners::Genesis).to receive(:default_engine).and_return(engine)
      idea = Legion::Extensions::Agentic::Imagination::Creativity::Helpers::Idea.new(
        mode: :divergent, seed_concepts: [:fixture], description: 'Compare two candidate plans'
      )
      result = described_class.creativity_to_genesis(idea: idea.to_h, trace_context: 'fixture')
      expect(result).to include(success: true, planted: true)
      expect(engine.seeds.values.first.raw_material).to eq([idea.description])
    end
  end

  describe '.genesis_to_greenhouse' do
    it 'uses a supported hypothesis type while retaining the actual concept definition' do
      engine = Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::GreenhouseEngine.new
      allow(Legion::Extensions::Agentic::Imagination::Greenhouse::Runners::CognitiveGreenhouse).to receive(:default_engine).and_return(engine)
      concept = Legion::Extensions::Agentic::Imagination::Genesis::Helpers::Concept.new(
        name: 'Candidate', definition: 'A candidate explanation', parent_seed_id: 'fixture', domain: :logical
      )
      expect(described_class.genesis_to_greenhouse(concept: concept.to_h)).to include(success: true)
      expect(engine.greenhouse.plants.map(&:to_h)).to contain_exactly(include(plant_type: :hypothesis, content: concept.definition))
    end
  end

  describe '.volcano_to_aurora' do
    it 'uses a real supported Aurora event and preserves its supplied domain' do
      engine = Legion::Extensions::Agentic::Imagination::Aurora::Helpers::AuroraEngine.new
      allow(Legion::Extensions::Agentic::Imagination::Aurora::Runners::CognitiveAurora).to receive(:default_engine).and_return(engine)
      result = described_class.volcano_to_aurora(eruption: { domain: :memory })
      expect(result).to include(success: true, event: include(aurora_type: :emergent, domain: :memory, contributing_subsystems: [:volcano]))
    end
  end

  describe '.greenhouse_to_garden' do
    it 'reads real harvested bloom rows rather than treating the harvested count as an idea' do
      source = Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::GreenhouseEngine.new
      target = Legion::Extensions::Agentic::Imagination::Garden::Helpers::GardenEngine.new
      allow(Legion::Extensions::Agentic::Imagination::Garden::Runners::CognitiveGarden).to receive(:default_engine).and_return(target)
      source.plant_in_greenhouse(plant_type: :hypothesis, domain: :logic, content: 'Candidate', growth_stage: :bloom)
      result = described_class.greenhouse_to_garden(harvest: { success: true, result: source.harvest })
      expect(result).to contain_exactly(include(success: true, plant: include(plant_type: :idea, domain: :logic, content: 'Candidate')))
      expect(target.all_plants.size).to eq(1)
    end
  end

  describe '.imagery_to_prospection' do
    it 'does not invent absent forecast measurements from a recommendation' do
      expect(Legion::Extensions::Agentic::Imagination::Prospection::Runners::Prospection).not_to receive(:imagine_future)
      expect(described_class.imagery_to_prospection(simulation: { recommendation: { action: 'Compare', confidence: :high } })).to be_nil
    end

    it 'calls the actual forecast operation only with explicitly supplied forecast measurements' do
      engine = Legion::Extensions::Agentic::Imagination::Prospection::Helpers::ProspectionEngine.new
      allow(Legion::Extensions::Agentic::Imagination::Prospection::Runners::Prospection).to receive(:prospection_engine).and_return(engine)
      simulation = Legion::Extensions::Agentic::Imagination::Imagery::Client.new.simulate(actions: ['Compare'])
      result = described_class.imagery_to_prospection(simulation: simulation, time_horizon: 2, predicted_valence: 0.4, predicted_arousal: 0.3)
      expect(result).to include(success: true)
      expect(engine.scenarios_for(domain: 'Compare').size).to eq(1)
    end
  end

  describe 'PIPELINE' do
    it 'has 5 entries' do
      expect(described_class::PIPELINE.size).to eq(5)
    end

    it 'maps all source keys to symbols' do
      described_class::PIPELINE.each do |source, target|
        expect(source).to be_a(Symbol)
        expect(target).to be_a(Symbol)
      end
    end
  end
end
