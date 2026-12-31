# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Greenhouse
          module Runners
            module CognitiveGreenhouse
              include Legion::Logging::Helper
              extend self

              include Legion::Extensions::Helpers::Lex if defined?(Legion::Extensions::Helpers::Lex)

              def plant_idea(plant_type:, domain:, content:, growth_stage: :seed, health: 0.5, engine: nil, **)
                unless Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::PLANT_TYPES.include?(plant_type)
                  raise ArgumentError, "unknown plant_type: #{plant_type.inspect}"
                end

                e = engine || default_engine
                result = e.plant_in_greenhouse(
                  plant_type:   plant_type,
                  domain:       domain,
                  content:      content,
                  growth_stage: growth_stage,
                  health:       health
                )

                log.debug { "[greenhouse] planted #{plant_type} in #{domain}: #{result[:seedling][:id][0..7]}" }
                { success: result[:planted], result: result }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :plant_idea)
                { success: false, error: e.message }
              end

              def tend_greenhouse(engine: nil, **)
                e = engine || default_engine
                result = e.grow_all!
                log.debug { "[greenhouse] grow_all: grew=#{result[:grew]} total=#{result[:total]} season=#{result[:season]}" }
                { success: true, result: result }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :tend_greenhouse)
                { success: false, error: e.message }
              end

              def adjust_environment(temperature: nil, humidity: nil, light_level: nil, engine: nil, **)
                e = engine || default_engine
                result = e.adjust_environment(temperature: temperature, humidity: humidity, light_level: light_level)
                log.debug { "[greenhouse] conditions adjusted: quality=#{result[:quality]}" }
                { success: true, result: result }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :adjust_environment)
                { success: false, error: e.message }
              end

              def advance_season(engine: nil, **)
                e = engine || default_engine
                result = e.cycle_season
                log.debug { "[greenhouse] season cycled to #{result[:season]}" }
                { success: true, result: result }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :advance_season)
                { success: false, error: e.message }
              end

              def harvest_ideas(engine: nil, **)
                e = engine || default_engine
                result = e.harvest
                log.debug { "[greenhouse] harvested #{result[:harvested]} blooms" }
                { success: true, result: result }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :harvest_ideas)
                { success: false, error: e.message }
              end

              def greenhouse_status(engine: nil, **)
                e = engine || default_engine
                result = e.greenhouse_report
                log.debug { "action=greenhouse_status fields=#{result.size}" }
                { success: true, result: result }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :greenhouse_status)
                { success: false, error: e.message }
              end

              private

              def default_engine
                @default_engine ||= Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::GreenhouseEngine.new
              end
            end
          end
        end
      end
    end
  end
end
