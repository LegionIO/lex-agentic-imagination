# frozen_string_literal: true

require 'legion/extensions/agentic/imagination/alchemy/actors/decay'
require 'legion/extensions/agentic/imagination/aurora/actors/decay'
require 'legion/extensions/agentic/imagination/creativity/actors/maintenance'
require 'legion/extensions/agentic/imagination/dream/actors/dream_cycle'
require 'legion/extensions/agentic/imagination/embodied_simulation/actors/maintenance'
require 'legion/extensions/agentic/imagination/greenhouse/actors/maintenance'
require 'legion/extensions/agentic/imagination/mental_simulation/actors/maintenance'
require 'legion/extensions/agentic/imagination/prospection/actors/decay'
require 'legion/extensions/agentic/imagination/time_travel/actors/maintenance'

RSpec.describe Legion::Extensions::Agentic::Imagination, 'actor intervals' do
  [
    [Legion::Extensions::Agentic::Imagination::Alchemy::Actor::Decay, :alchemy, :decay_interval, 120],
    [Legion::Extensions::Agentic::Imagination::Aurora::Actor::Decay, :aurora, :decay_interval, 60],
    [Legion::Extensions::Agentic::Imagination::Creativity::Actor::Maintenance, :creativity, :maintenance_interval, 30],
    [Legion::Extensions::Agentic::Imagination::Dream::Actor::DreamCycle, :dream, :cycle_interval, 300],
    [Legion::Extensions::Agentic::Imagination::EmbodiedSimulation::Actor::Maintenance, :embodied_simulation, :maintenance_interval, 60],
    [Legion::Extensions::Agentic::Imagination::Greenhouse::Actor::Maintenance, :greenhouse, :maintenance_interval, 120],
    [Legion::Extensions::Agentic::Imagination::MentalSimulation::Actor::Maintenance, :mental_simulation, :maintenance_interval, 300],
    [Legion::Extensions::Agentic::Imagination::Prospection::Actor::Decay, :prospection, :decay_interval, 300],
    [Legion::Extensions::Agentic::Imagination::TimeTravel::Actor::Maintenance, :time_travel, :maintenance_interval, 60]
  ].each do |actor, section, key, seconds|
    it "uses #{section}.#{key} at timer startup and preserves its original default" do
      target = actor.allocate
      expect(target.time).to eq(seconds)
      expect(target.run_now?).to be(false)
      expect(target.use_runner?).to be(section == :dream)
      expect(target.generate_task?).to be(section == :dream)
      expect(target.check_subtask?).to be(false)
      settings = { agentic: { imagination: { section => { key => 17.5 } } } }
      Legion::Settings.with_overlay(extensions: settings) { expect(target.time).to eq(17.5) }
      expect(target.time).to eq(seconds)
    end

    it "rejects an invalid #{section}.#{key} before scheduling work" do
      [0, -1, nil, false, '30', Float::NAN, Float::INFINITY].each do |value|
        settings = { agentic: { imagination: { section => { key => value } } } }
        Legion::Settings.with_overlay(extensions: settings) do
          expect { actor.allocate.time }.to raise_error(ArgumentError, /#{section}\.#{key}/)
        end
      end
    end
  end
end
