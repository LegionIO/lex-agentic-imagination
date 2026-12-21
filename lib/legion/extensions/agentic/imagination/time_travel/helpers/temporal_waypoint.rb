# frozen_string_literal: true

require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/time_travel/helpers/constants'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module TimeTravel
          module Helpers
            class TemporalWaypoint
              attr_reader :index, :description, :temporal_distance, :perspective,
                          :vividness, :emotional_charge, :confidence, :constructed_detail

              def initialize(index:, description:, temporal_distance:,
                             perspective: Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_perspective],
                             vividness: Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_vividness],
                             confidence: Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_confidence],
                             emotional_charge: Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_emotional_charge],
                             **attributes)
                @index             = index
                @description       = description
                @temporal_distance = temporal_distance.to_f
                @perspective = resolve_perspective(perspective)
                @vividness = vividness.to_f.clamp(Legion::Extensions::Agentic::Imagination.settings[:time_travel][:vividness_floor], 1.0)
                @emotional_charge = emotional_charge.to_f.clamp(-1.0, 1.0)
                @confidence = confidence.to_f.clamp(0.0, 1.0)
                @constructed_detail = attributes.fetch(:constructed, false)
              end

              def emotionally_enhanced?(**)
                @emotional_charge.abs >= Legion::Extensions::Agentic::Imagination.settings[:time_travel][:emotional_threshold]
              end

              def distant?(**)
                @temporal_distance > Legion::Extensions::Agentic::Imagination.settings[:time_travel][:distant_after_days]
              end

              def decay_vividness!(**)
                travel = Legion::Extensions::Agentic::Imagination.settings[:time_travel]
                @vividness = (@vividness - travel[:vividness_decay]).clamp(travel[:vividness_floor], 1.0)
              end

              def to_h(**)
                {
                  index:                @index,
                  description:          @description,
                  temporal_distance:    @temporal_distance,
                  perspective:          @perspective,
                  vividness:            @vividness,
                  emotional_charge:     @emotional_charge,
                  confidence:           @confidence,
                  constructed_detail:   @constructed_detail,
                  emotionally_enhanced: emotionally_enhanced?,
                  distant:              distant?
                }
              end

              private

              def resolve_perspective(perspective)
                sym = perspective.to_sym
                return sym if Legion::Extensions::Agentic::Imagination::TimeTravel::Helpers::Constants::TEMPORAL_PERSPECTIVES.include?(sym)

                Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_perspective].to_sym
              end
            end
          end
        end
      end
    end
  end
end
