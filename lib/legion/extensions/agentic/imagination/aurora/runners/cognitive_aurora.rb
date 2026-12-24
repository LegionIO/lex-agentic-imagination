# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Aurora
          module Runners
            module CognitiveAurora
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def detect_aurora(type: :emergent, domain: :perception, contributing_subsystems: [],
                                luminosity: Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::DEFAULT_LUMINOSITY,
                                harmony_score: 0.5, engine: nil, **)
                names = [type, domain, *Array(contributing_subsystems)]
                unless names.all? { |value| value.is_a?(Symbol) || (value.is_a?(String) && value.valid_encoding?) }
                  return { success: false, error: 'Aurora type, domain and subsystems must be names' }
                end
                unless [luminosity, harmony_score].all? { |value| value.is_a?(Numeric) && value.real? && value.finite? }
                  return { success: false, error: 'Aurora luminosity and harmony must be finite numbers' }
                end

                target_engine = engine || default_engine
                event = target_engine.detect_aurora(
                  type:                    type,
                  domain:                  domain,
                  contributing_subsystems: contributing_subsystems,
                  luminosity:              luminosity,
                  harmony_score:           harmony_score
                )
                return { success: false, error: 'Unknown aurora type or domain' } unless event

                log.debug do
                  "[cognitive_aurora] detected aurora: type=#{type} domain=#{domain} " \
                    "luminosity=#{luminosity.round(2)} harmony=#{harmony_score.round(2)} " \
                    "id=#{event.id}"
                end

                { success: true, event: event.to_h }
              rescue IOError, SystemCallError => e
                handle_exception(e, level: :error, operation: :detect_aurora)
                { success: false, error: e.message }
              end

              def fade_all(engine: nil, **)
                target_engine = engine || default_engine
                before_count = target_engine.brilliant_events.size
                target_engine.fade_all!
                after_count = target_engine.brilliant_events.size

                log.debug { "[cognitive_aurora] fade_all: brilliant #{before_count} -> #{after_count}" }
                { success: true, faded: true, brilliant_before: before_count, brilliant_after: after_count }
              rescue IOError, SystemCallError => e
                handle_exception(e, level: :error, operation: :fade_all)
                { success: false, error: e.message }
              end

              def list_brilliant(limit: 10, engine: nil, **)
                return { success: false, error: 'limit must be a nonnegative integer' } unless limit.is_a?(Integer) && limit >= 0

                target_engine = engine || default_engine
                events = target_engine.brilliant_events.sort_by { |e| -e.luminosity }.first(limit)

                log.debug { "[cognitive_aurora] list_brilliant: found #{events.size} brilliant events (limit=#{limit})" }
                { success: true, events: events.map(&:to_h), count: events.size }
              rescue IOError, SystemCallError => e
                handle_exception(e, level: :error, operation: :list_brilliant)
                { success: false, error: e.message }
              end

              def aurora_status(engine: nil, **)
                target_engine = engine || default_engine
                report = target_engine.aurora_report

                log.debug do
                  "[cognitive_aurora] status: total=#{report[:total_events]} " \
                    "luminosity=#{report[:overall_luminosity].round(2)} " \
                    "harmony=#{report[:overall_harmony].round(2)}"
                end

                { success: true, report: report }
              rescue IOError, SystemCallError => e
                handle_exception(e, level: :error, operation: :aurora_status)
                { success: false, error: e.message }
              end

              private

              def default_engine
                @default_engine ||= Legion::Extensions::Agentic::Imagination::Aurora::Helpers::AuroraEngine.new
              end
            end
          end
        end
      end
    end
  end
end
