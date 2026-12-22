# frozen_string_literal: true

require 'legion/logging'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/time_travel/helpers/time_traveler'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module TimeTravel
          module Runners
            module MentalTimeTravel
              include Legion::Logging::Helper
              extend self

              def create_journey(journey_type:, domain:, destination:, temporal_target:,
                                 perspective: Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_perspective], **)
                log.debug { "[mental_time_travel] create_journey type=#{journey_type} domain=#{domain}" }
                journey = traveler.create_journey(
                  journey_type:    journey_type,
                  domain:          domain,
                  destination:     destination,
                  temporal_target: temporal_target,
                  perspective:     perspective
                )
                unless journey
                  log.debug { 'action=create_journey status=skipped reason=journeys_disabled' }
                  return { success: false, error: :journeys_disabled }
                end

                { success: true, journey_id: journey.id, journey_type: journey.journey_type, state: journey.state }
              rescue Legion::Extensions::Agentic::Imagination::TimeTravel::Helpers::MentalJourney::InvalidJourneyType => e
                handle_exception(e, level: :warn, operation: :create_journey)
                { success: false, error: e.message }
              end

              def add_journey_waypoint(journey_id:, description:, temporal_distance:,
                                       vividness: Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_vividness],
                                       confidence: Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_confidence],
                                       emotional_charge: Legion::Extensions::Agentic::Imagination.settings[:time_travel][:default_emotional_charge],
                                       constructed: nil, **)
                log.debug { "[mental_time_travel] add_waypoint journey=#{journey_id[0..7]}" }
                traveler.add_waypoint(
                  journey_id:        journey_id,
                  description:       description,
                  temporal_distance: temporal_distance,
                  vividness: vividness, confidence: confidence,
                  emotional_charge: emotional_charge, constructed: constructed
                )
              end

              def travel_to(journey_id:, **)
                log.debug { "[mental_time_travel] travel_to journey=#{journey_id[0..7]}" }
                traveler.travel(journey_id: journey_id)
              end

              def arrive_at(journey_id:, **)
                log.debug { "[mental_time_travel] arrive_at journey=#{journey_id[0..7]}" }
                traveler.arrive(journey_id: journey_id)
              end

              def reflect_on(journey_id:, **)
                log.debug { "[mental_time_travel] reflect_on journey=#{journey_id[0..7]}" }
                result = traveler.reflect(journey_id: journey_id)
                log.debug { "[mental_time_travel] narrative_coherence=#{result[:narrative_coherence]}" }
                result
              end

              def complete_journey(journey_id:, **)
                log.debug { "[mental_time_travel] complete_journey journey=#{journey_id[0..7]}" }
                traveler.complete_journey(journey_id: journey_id)
              end

              def retrospect(domain:, waypoints:, **)
                log.debug { "[mental_time_travel] retrospect domain=#{domain} waypoints=#{waypoints.size}" }
                journey = traveler.retrospect(domain: domain, waypoints: waypoints)
                build_journey_result(journey)
              end

              def prospect(domain:, waypoints:, **)
                log.debug { "[mental_time_travel] prospect domain=#{domain} waypoints=#{waypoints.size}" }
                journey = traveler.prospect(domain: domain, waypoints: waypoints)
                build_journey_result(journey)
              end

              def emotional_arc(journey_id:, **)
                log.debug { "[mental_time_travel] emotional_arc journey=#{journey_id[0..7]}" }
                traveler.emotional_arc_for(journey_id: journey_id)
              end

              def confabulation_report(**)
                log.debug { '[mental_time_travel] confabulation_report' }
                { success: true }.merge(traveler.confabulation_report)
              end

              def autonoetic_status(**)
                log.debug { '[mental_time_travel] autonoetic_status' }
                {
                  success:          true,
                  autonoetic_level: traveler.autonoetic_level,
                  autonoetic_label: traveler.autonoetic_label,
                  journey_count:    traveler.journeys.size
                }
              end

              def update_mental_time_travel(**)
                log.debug { '[mental_time_travel] update (decay tick)' }
                traveler.decay_all
                { success: true, journey_count: traveler.journeys.size }
              end

              def mental_time_travel_stats(**)
                log.debug { '[mental_time_travel] stats' }
                report   = traveler.confabulation_report
                by_type  = {
                  retrospection: traveler.journeys_by_type(type: :retrospection).size,
                  prospection:   traveler.journeys_by_type(type: :prospection).size
                }
                {
                  success:                    true,
                  journey_count:              traveler.journeys.size,
                  history_count:              traveler.history.size,
                  autonoetic_level:           traveler.autonoetic_level,
                  autonoetic_label:           traveler.autonoetic_label,
                  average_confabulation_rate: report[:average_confabulation_rate],
                  journeys_by_type:           by_type
                }
              end

              private

              def traveler
                @traveler ||= Legion::Extensions::Agentic::Imagination::TimeTravel::Helpers::TimeTraveler.new
              end

              def build_journey_result(journey)
                unless journey
                  log.debug { 'action=build_journey_result status=skipped reason=journeys_disabled' }
                  return { success: false, error: :journeys_disabled }
                end

                {
                  success:             true,
                  journey_id:          journey.id,
                  journey_type:        journey.journey_type,
                  state:               journey.state,
                  narrative_coherence: journey.narrative_coherence,
                  waypoint_count:      journey.waypoints.size
                }
              end
            end
          end
        end
      end
    end
  end
end
