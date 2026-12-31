# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/liminal/helpers/crossing_lifecycle'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Liminal
          module Runners
            module CognitiveLiminal
              include Legion::Logging::Helper

              extend self

              include Legion::Extensions::Agentic::Imagination::Liminal::Helpers::CrossingLifecycle
              include Legion::Extensions::Helpers::Lex if defined?(Legion::Extensions::Helpers::Lex)

              def begin_crossing(origin:, destination:, domain: :general, ambiguity: nil, engine: nil, **)
                eng = engine || default_engine
                crossing = eng.begin_crossing(origin: origin, destination: destination, domain: domain,
                                              ambiguity: ambiguity || Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::DEFAULT_AMBIGUITY)
                log.info { 'action=begin_crossing status=completed' }
                { success: true, crossing: crossing.to_h }
              end

              def advance_crossing(crossing_id:, engine: nil, **)
                eng = engine || default_engine
                crossing = eng.advance_crossing(crossing_id: crossing_id)
                unless crossing
                  log.info { 'action=advance_crossing status=skipped reason=crossing_not_found' }
                  return { success: false, error: 'crossing not found' }
                end

                log.info { 'action=advance_crossing status=completed' }
                { success: true, crossing: crossing.to_h }
              end

              def dissolve_crossing(crossing_id:, engine: nil, **)
                eng = engine || default_engine
                crossing = eng.dissolve_crossing(crossing_id: crossing_id)
                unless crossing
                  log.info { 'action=dissolve_crossing status=skipped reason=crossing_not_found' }
                  return { success: false, error: 'crossing not found' }
                end

                log.info { 'action=dissolve_crossing status=completed' }
                { success: true, crossing: crossing.to_h }
              end

              def crystallize_crossing(crossing_id:, engine: nil, **)
                eng = engine || default_engine
                crossing = eng.crystallize_crossing(crossing_id: crossing_id)
                unless crossing
                  log.info { 'action=crystallize_crossing status=skipped reason=crossing_not_found' }
                  return { success: false, error: 'crossing not found' }
                end

                log.info { 'action=crystallize_crossing status=completed' }
                { success: true, crossing: crossing.to_h }
              end

              def active_crossings(engine: nil, **)
                eng = engine || default_engine
                crossings = eng.active_crossings
                log.debug { "action=active_crossings count=#{crossings.size}" }
                { success: true, count: crossings.size, crossings: crossings.map(&:to_h) }
              end

              def liminal_crossings(engine: nil, **)
                eng = engine || default_engine
                crossings = eng.liminal_crossings
                log.debug { "action=liminal_crossings count=#{crossings.size}" }
                { success: true, count: crossings.size, crossings: crossings.map(&:to_h) }
              end

              def fertile_crossings(engine: nil, **)
                eng = engine || default_engine
                crossings = eng.fertile_crossings
                log.debug { "action=fertile_crossings count=#{crossings.size}" }
                { success: true, count: crossings.size, crossings: crossings.map(&:to_h) }
              end

              def liminal_status(engine: nil, **)
                eng = engine || default_engine
                report = eng.liminal_report
                log.debug { 'action=liminal_status status=completed' }
                { success: true, **report }
              end
            end
          end
        end
      end
    end
  end
end
