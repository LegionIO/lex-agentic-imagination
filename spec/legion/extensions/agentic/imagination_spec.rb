# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Legion::Extensions::Agentic::Imagination do
  it 'keeps remote invocation and MCP tool discovery off at the extension root' do
    expect(described_class).to be_a(Legion::Extensions::Core)
    expect(described_class.remote_invocable?).to be(false)
    expect(described_class.mcp_tools?).to be(false)
  end

  {
    Legion::Extensions::Agentic::Imagination::Alchemy::Runners::CognitiveAlchemy              => %i[
      create_substance advance_stage catalyze react list_substances decay_all alchemy_status
    ],
    Legion::Extensions::Agentic::Imagination::Aurora::Runners::CognitiveAurora                => %i[
      detect_aurora fade_all list_brilliant aurora_status
    ],
    Legion::Extensions::Agentic::Imagination::Constellation::Runners::CognitiveConstellation  => %i[
      discover_star form_constellation navigate list_stars list_constellations sky_status
    ],
    Legion::Extensions::Agentic::Imagination::Creativity::Runners::Creativity                 => %i[
      creative_tick diverge blend_concepts evaluate_ideas adopt_idea creative_status creativity_stats
    ],
    Legion::Extensions::Agentic::Imagination::Dream::Runners::DreamCycle                      => %i[
      execute_dream_cycle phase_memory_audit phase_association_walk phase_contradiction_resolution
      phase_identity_entropy_check phase_agenda_formation phase_consolidation_commit phase_knowledge_promotion
      phase_dream_reflection phase_dream_narration
    ],
    Legion::Extensions::Agentic::Imagination::EmbodiedSimulation::Runners::EmbodiedSimulation => %i[
      create_simulation add_simulation_step complete_simulation rehearse_action run_counterfactual evaluate_simulation
      compare_simulations calibrate_simulation update_embodied_simulation embodied_simulation_stats
    ],
    Legion::Extensions::Agentic::Imagination::Garden::Runners::CognitiveGarden                => %i[
      plant_seed create_plot grow water list_plants garden_status
    ],
    Legion::Extensions::Agentic::Imagination::Genesis::Runners::Genesis                       => %i[
      plant_seed germinate_seed birth_concept nurture_concept prune_seed cross_pollinate adopt_concept concept_fitness
      novelty_landscape genesis_rate most_adopted orphan_concepts genesis_report
    ],
    Legion::Extensions::Agentic::Imagination::Greenhouse::Runners::CognitiveGreenhouse        => %i[
      plant_idea tend_greenhouse adjust_environment advance_season harvest_ideas greenhouse_status
    ],
    Legion::Extensions::Agentic::Imagination::Imagery::Runners::Imagination                   => %i[
      simulate what_if compare record_actual_outcome imagination_stats
    ],
    Legion::Extensions::Agentic::Imagination::Liminal::Runners::CognitiveLiminal              => %i[
      begin_crossing advance_crossing dissolve_crossing crystallize_crossing active_crossings liminal_crossings
      fertile_crossings liminal_status
    ],
    Legion::Extensions::Agentic::Imagination::Lucidity::Runners::CognitiveLucidity            => %i[
      begin_dream reality_test steer_dream end_dream lucidity_status journal_entries
    ],
    Legion::Extensions::Agentic::Imagination::MentalSimulation::Runners::MentalSimulation     => %i[
      create_mental_simulation add_simulation_step run_mental_simulation abort_mental_simulation
      assess_mental_simulation favorable_simulations_report failed_simulations_report riskiest_simulations_report
      prune_completed mental_simulation_stats
    ],
    Legion::Extensions::Agentic::Imagination::Origami::Runners::CognitiveOrigami              => %i[
      create fold unfold list_figures origami_status
    ],
    Legion::Extensions::Agentic::Imagination::Prospection::Runners::Prospection               => %i[
      imagine_future resolve_future forecast_accuracy near_future_scenarios vivid_scenarios scenarios_in_domain
      update_prospection prospection_stats
    ],
    Legion::Extensions::Agentic::Imagination::TimeTravel::Runners::MentalTimeTravel           => %i[
      create_journey add_journey_waypoint travel_to arrive_at reflect_on complete_journey retrospect prospect
      emotional_arc confabulation_report autonoetic_status update_mental_time_travel mental_time_travel_stats
    ],
    Legion::Extensions::Agentic::Imagination::Volcano::Runners::CognitiveVolcano              => %i[
      create_magma create_chamber pressurize trigger_eruption list_chambers pressure_status
    ]
  }.each do |runner, operations|
    it "preserves only intended operations in both native discovery surfaces for #{runner}" do
      expect(runner.public_instance_methods(false)).to match_array(operations)
      singleton = runner.methods(false) - %i[scheduled_tasks runner_description]
      expect(runner.public_instance_methods(false) | singleton).to match_array(operations)
      expect(runner.protected_instance_methods(false)).to be_empty
      expect(runner.private_instance_methods(false)).to be_empty
    end
  end

  it 'keeps support with named local helpers and retains keyword context without changing Ruby constructor visibility' do
    pending = [described_class]
    owners = []
    until pending.empty?
      owner = pending.shift
      next if owners.include?(owner)

      owners << owner
      owner.constants(false).each do |name|
        child = owner.const_get(name, false)
        pending << child if child.is_a?(Module) && child.name&.start_with?('Legion::Extensions::Agentic::Imagination::')
      end
    end
    owners.each do |owner|
      expect(owner.protected_instance_methods(false)).to be_empty
      expect(owner.private_instance_methods(false) - [:initialize]).to be_empty
      methods = owner.instance_methods(false) + owner.private_instance_methods(false)
      methods.each do |name|
        parameters = owner.instance_method(name).parameters
        next unless parameters.any? { |type, _| %i[key keyreq].include?(type) }

        expect(parameters.any? { |type, _| type == :keyrest }).to be(true), "#{owner}##{name} rejects extra keyword context"
      end
    end
    expect(Legion::Extensions::Agentic::Imagination::Dream::Client.new.method(:prepare_journal).owner)
      .to eq(Legion::Extensions::Agentic::Imagination::Dream::Helpers::JournalPreparation)
  end
end
