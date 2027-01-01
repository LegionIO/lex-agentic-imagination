# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Helpers
          module CrossModule
            extend Legion::Logging::Helper

            extend self

            def creativity_to_genesis(idea:, **)
              Legion::Extensions::Agentic::Imagination::Genesis::Runners::Genesis.plant_seed(
                raw_material: idea[:description] || idea[:content] || idea.to_s,
                domain:       idea[:domain] || :abstract
              )
            end

            def genesis_to_greenhouse(concept:, **)
              Legion::Extensions::Agentic::Imagination::Greenhouse::Runners::CognitiveGreenhouse.plant_idea(
                plant_type:   :hypothesis,
                domain:       concept[:domain] || :general,
                content:      concept[:definition] || concept[:name] || concept.to_s,
                growth_stage: :seed
              )
            end

            def volcano_to_aurora(eruption:, **)
              Legion::Extensions::Agentic::Imagination::Aurora::Runners::CognitiveAurora.detect_aurora(
                type:                    :emergent,
                domain:                  eruption[:domain] || :perception,
                contributing_subsystems: [:volcano]
              )
            end

            def greenhouse_to_garden(harvest:, **)
              blooms = harvest.dig(:result, :blooms) || harvest[:blooms]
              # Earlier direct callers supplied rows under :harvested. The real
              # Greenhouse result uses that field for a count, not its rows.
              blooms ||= harvest[:harvested] if harvest[:harvested].is_a?(Array)
              Array(blooms).map do |idea|
                Legion::Extensions::Agentic::Imagination::Garden::Runners::CognitiveGarden.plant_seed(
                  plant_type: :idea,
                  domain:     idea[:domain] || :general,
                  content:    idea[:content] || idea.to_s
                )
              end
            end

            def imagery_to_prospection(simulation:, time_horizon: nil, predicted_valence: nil, predicted_arousal: nil, **)
              rec = simulation[:recommendation]
              return nil unless rec

              if [time_horizon, predicted_valence, predicted_arousal].any?(&:nil?)
                log.warn { 'action=imagery_to_prospection status=deferred reason=missing_forecast_inputs' }
                return nil
              end

              Legion::Extensions::Agentic::Imagination::Prospection::Runners::Prospection.imagine_future(
                domain: rec[:action].to_s, description: rec[:action].to_s,
                time_horizon: time_horizon, predicted_valence: predicted_valence, predicted_arousal: predicted_arousal,
                confidence: rec[:confidence] == :high ? 0.8 : 0.5
              )
            end

            PIPELINE = {
              creativity: :genesis,
              genesis:    :greenhouse,
              greenhouse: :garden,
              volcano:    :aurora,
              imagery:    :prospection
            }.freeze

            def pipeline_for(source)
              Legion::Extensions::Agentic::Imagination::Helpers::CrossModule::PIPELINE[source.to_sym]
            end
          end
        end
      end
    end
  end
end
