# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Garden
          module Runners
            module CognitiveGarden
              include Legion::Logging::Helper
              extend self

              def plant_seed(plant_type:, domain:, content:,
                             health: nil, water_level: nil, engine: nil, **)
                eng = resolve_engine(engine)
                p   = eng.plant_seed(plant_type: plant_type, domain: domain, content: content,
                                     health: health, water_level: water_level)
                log.debug { 'action=plant_seed status=completed' }
                { success: true, plant: p.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :plant_seed)
                { success: false, error: e.message }
              end

              def create_plot(soil_type: :loamy, fertility: nil, sunlight: nil, engine: nil, **)
                eng  = resolve_engine(engine)
                plot = eng.create_plot(soil_type: soil_type, fertility: fertility, sunlight: sunlight)
                log.debug { 'action=create_plot status=completed' }
                { success: true, plot: plot.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :create_plot)
                { success: false, error: e.message }
              end

              def grow(plant_id:, rate: nil, engine: nil, **)
                eng = resolve_engine(engine)
                p   = eng.grow_plant(plant_id: plant_id, rate: rate || Legion::Extensions::Agentic::Imagination::Garden::Helpers::Constants::GROWTH_RATE)
                log.debug { 'action=grow status=completed' }
                { success: true, plant: p.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :grow)
                { success: false, error: e.message }
              end

              def water(plant_id:, amount: nil, engine: nil, **)
                eng = resolve_engine(engine)
                p   = eng.water_plant(plant_id: plant_id, amount: amount || 0.2)
                log.debug { 'action=water status=completed' }
                { success: true, plant: p.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :water)
                { success: false, error: e.message }
              end

              def list_plants(engine: nil, plant_type: nil, **)
                eng     = resolve_engine(engine)
                results = eng.all_plants
                results = results.select { |p| p.plant_type == plant_type.to_sym } if plant_type
                log.debug { "action=list_plants count=#{results.size}" }
                { success: true, plants: results.map(&:to_h), count: results.size }
              end

              def garden_status(engine: nil, **)
                eng = resolve_engine(engine)
                log.debug { 'action=garden_status status=completed' }
                { success: true, report: eng.garden_report }
              end

              include Legion::Extensions::Helpers::Lex if defined?(Legion::Extensions::Helpers::Lex)

              private

              def resolve_engine(engine)
                engine || default_engine
              end

              def default_engine
                @default_engine ||= Legion::Extensions::Agentic::Imagination::Garden::Helpers::GardenEngine.new
              end
            end
          end
        end
      end
    end
  end
end
