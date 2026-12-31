# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Volcano
          module Runners
            module CognitiveVolcano
              include Legion::Logging::Helper
              extend self

              include Legion::Extensions::Helpers::Lex if defined?(Legion::Extensions::Helpers::Lex)

              def create_magma(magma_type:, domain:, content:, source:, pressure: 0.0, engine: nil, **)
                unless Legion::Extensions::Agentic::Imagination::Volcano::Helpers::Constants::MAGMA_TYPES.include?(magma_type)
                  return { success: false, error: :invalid_magma_type, valid_types: Legion::Extensions::Agentic::Imagination::Volcano::Helpers::Constants::MAGMA_TYPES }
                end

                magma = resolve_engine(engine).create_magma(
                  magma_type: magma_type,
                  domain:     domain,
                  content:    content,
                  source:     source,
                  pressure:   pressure
                )

                log.debug do
                  "[cognitive_volcano] created magma type=#{magma_type} domain=#{domain} " \
                    "pressure=#{magma.pressure.round(2)} id=#{magma.magma_id[0..7]}"
                end

                { success: true, magma: magma.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :create_magma)
                { success: false, error: e.message }
              end

              def create_chamber(name:, temperature: 0.5, structural_integrity: 1.0, engine: nil, **)
                chamber = resolve_engine(engine).create_chamber(
                  name:                 name,
                  temperature:          temperature,
                  structural_integrity: structural_integrity
                )

                log.debug { "[cognitive_volcano] created chamber name=#{name} id=#{chamber.chamber_id[0..7]}" }

                { success: true, chamber: chamber.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :create_chamber)
                { success: false, error: e.message }
              end

              def pressurize(magma_id:, rate: Legion::Extensions::Agentic::Imagination::Volcano::Helpers::Constants::PRESSURE_RATE, engine: nil, **)
                magma = resolve_engine(engine).pressurize_magma(magma_id: magma_id, rate: rate)
                unless magma
                  log.debug { 'action=pressurize status=skipped reason=magma_not_found' }
                  return { success: false, error: :magma_not_found, magma_id: magma_id }
                end

                log.debug do
                  "[cognitive_volcano] pressurized magma=#{magma_id[0..7]} " \
                    "pressure=#{magma.pressure.round(2)} critical=#{magma.critical?}"
                end

                { success: true, magma: magma.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :pressurize)
                { success: false, error: e.message }
              end

              def trigger_eruption(chamber_id:, engine: nil, **)
                result = resolve_engine(engine).trigger_eruption(chamber_id: chamber_id)

                if result[:erupted]
                  log.info("[cognitive_volcano] eruption! chamber=#{chamber_id[0..7]} " \
                           "type=#{result[:eruption_type]} intensity=#{result[:intensity_label]}")
                else
                  log.debug { "[cognitive_volcano] no eruption chamber=#{chamber_id[0..7]} reason=#{result[:reason]}" }
                end

                result.merge(success: result[:erupted])
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :trigger_eruption)
                { success: false, error: e.message }
              end

              def list_chambers(engine: nil, **)
                chambers = resolve_engine(engine).all_chambers.map(&:to_h)
                log.debug { "[cognitive_volcano] list_chambers count=#{chambers.size}" }
                { success: true, chambers: chambers, count: chambers.size }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :list_chambers)
                { success: false, error: e.message }
              end

              def pressure_status(engine: nil, **)
                report = resolve_engine(engine).pressure_report
                log.debug do
                  "[cognitive_volcano] pressure_status avg=#{report[:pressure_label]} " \
                    "critical=#{report[:critical_count]}"
                end
                report.merge(success: true)
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :pressure_status)
                { success: false, error: e.message }
              end

              private

              def resolve_engine(engine)
                engine || volcano_engine
              end

              def volcano_engine
                @volcano_engine ||= Legion::Extensions::Agentic::Imagination::Volcano::Helpers::VolcanoEngine.new
              end
            end
          end
        end
      end
    end
  end
end
