# frozen_string_literal: true

require 'securerandom'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/time_travel/helpers/temporal_waypoint'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module TimeTravel
          module Helpers
            class MentalJourney
              class InvalidJourneyType < ArgumentError; end

              attr_reader :id, :journey_type, :domain, :destination_description,
                          :temporal_target, :waypoints, :state, :perspective,
                          :created_at, :narrative_coherence

              def initialize(journey_type:, domain:, destination_description:,
                             temporal_target:, perspective: Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_perspective], **)
                @id                      = SecureRandom.uuid
                @journey_type            = validate_journey_type!(journey_type)
                @domain                  = domain
                @destination_description = destination_description
                @temporal_target         = temporal_target.to_f
                @perspective             = validate_perspective!(perspective)
                @waypoints               = []
                @state                   = :planning
                @created_at              = Time.now.utc
                @narrative_coherence     = 0.0
              end

              def add_waypoint(description:, temporal_distance:,
                               vividness: Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_vividness],
                               confidence: Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_confidence],
                               emotional_charge: Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_emotional_charge],
                               constructed: false, **)
                return false if @waypoints.size >= Legion::Extensions::Agentic::Imagination.settings[:time_travel][:max_waypoints_per_journey]

                wp = Legion::Extensions::Agentic::Imagination::TimeTravel::Helpers::TemporalWaypoint.new(
                  index:             @waypoints.size,
                  description:       description,
                  temporal_distance: temporal_distance,
                  perspective:       @perspective,
                  vividness:         vividness,
                  emotional_charge:  emotional_charge,
                  confidence:        confidence,
                  constructed:       constructed
                )
                @waypoints << wp
                true
              end

              def travel(**)
                return false unless @state == :planning

                @state = :traveling
                true
              end

              def arrive(**)
                return false unless @state == :traveling

                @state = :arrived
                true
              end

              def reflect(**)
                return false unless @state == :arrived

                @state = :reflecting
                @narrative_coherence = compute_narrative_coherence
                true
              end

              def complete(**)
                return false unless @state == :reflecting

                @state = :completed
                true
              end

              def emotional_arc(**)
                @waypoints.map(&:emotional_charge)
              end

              def confabulation_rate(**)
                return 0.0 if @waypoints.empty?

                constructed = @waypoints.count(&:constructed_detail)
                constructed.to_f / @waypoints.size
              end

              def aggregate_vividness(**)
                return 0.0 if @waypoints.empty?

                @waypoints.sum(&:vividness) / @waypoints.size
              end

              def retrospective?(**)
                @journey_type == :retrospection
              end

              def prospective?(**)
                @journey_type == :prospection
              end

              def decay_vividness(**)
                @waypoints.each(&:decay_vividness!)
              end

              def to_h(**)
                {
                  id:                      @id,
                  journey_type:            @journey_type,
                  domain:                  @domain,
                  destination_description: @destination_description,
                  temporal_target:         @temporal_target,
                  perspective:             @perspective,
                  state:                   @state,
                  waypoints:               @waypoints.map(&:to_h),
                  narrative_coherence:     @narrative_coherence,
                  emotional_arc:           emotional_arc,
                  confabulation_rate:      confabulation_rate,
                  aggregate_vividness:     aggregate_vividness,
                  created_at:              @created_at
                }
              end

              def compute_narrative_coherence
                return 0.0 if @waypoints.empty?

                @waypoints.sum { |wp| wp.vividness * wp.confidence } / @waypoints.size
              end

              def validate_journey_type!(type)
                sym = type.to_sym
                unless Legion::Extensions::Agentic::Imagination::TimeTravel::Helpers::Constants::JOURNEY_TYPES.include?(sym)
                  raise Legion::Extensions::Agentic::Imagination::TimeTravel::Helpers::MentalJourney::InvalidJourneyType, "invalid journey_type: #{type}"
                end

                sym
              end

              def validate_perspective!(perspective)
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
