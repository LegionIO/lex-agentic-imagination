# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module TimeTravel
          module Helpers
            module JourneyPlanning
              include Legion::Logging::Helper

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
