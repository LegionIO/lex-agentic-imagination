# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/greenhouse/helpers/cultivation'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Greenhouse
          module Runners
            module CognitiveGreenhouse
              include Legion::Logging::Helper
              include Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Cultivation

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

                log.info { "[greenhouse] planted #{plant_type} in #{domain}: #{result[:seedling][:id][0..7]}" }
                { success: result[:planted], result: result }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :plant_idea)
                { success: false, error: e.message }
              end

              def tend_greenhouse(engine: nil, **)
                e = engine || default_engine
                result = e.grow_all!
                log.info { "[greenhouse] grow_all: grew=#{result[:grew]} total=#{result[:total]} season=#{result[:season]}" }
                { success: true, result: result }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :tend_greenhouse)
                { success: false, error: e.message }
              end

              def adjust_environment(temperature: nil, humidity: nil, light_level: nil, engine: nil, **)
                e = engine || default_engine
                result = e.adjust_environment(temperature: temperature, humidity: humidity, light_level: light_level)
                log.info { "[greenhouse] conditions adjusted: quality=#{result[:quality]}" }
                { success: true, result: result }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :adjust_environment)
                { success: false, error: e.message }
              end

              def advance_season(engine: nil, **)
                e = engine || default_engine
                result = e.cycle_season
                log.info { "[greenhouse] season cycled to #{result[:season]}" }
                { success: true, result: result }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :advance_season)
                { success: false, error: e.message }
              end

              def harvest_ideas(engine: nil, **)
                e = engine || default_engine
                result = e.harvest
                log.info { "[greenhouse] harvested #{result[:harvested]} blooms" }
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
            end
          end
        end
      end
    end
  end
end
