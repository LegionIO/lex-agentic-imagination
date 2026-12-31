# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Greenhouse
          module Helpers
            class Greenhouse
              include Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants

              SEASON_CYCLE = Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::SEASONS.freeze

              attr_reader :temperature, :humidity, :light_level, :season, :plants, :created_at, :cycles_completed

              def initialize(temperature: 22.0, humidity: 0.65, light_level: 0.75, season: :spring, **)
                unless Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::SEASONS.include?(season)
                  raise ArgumentError, "unknown season: #{season.inspect}"
                end

                @temperature      = temperature.clamp(0.0, 50.0)
                @humidity         = humidity.clamp(0.0, 1.0)
                @light_level      = light_level.clamp(0.0, 1.0)
                @season           = season
                @plants           = []
                @created_at       = Time.now.utc
                @cycles_completed = 0
              end

              def plant!(seedling)
                unless seedling.is_a?(Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Seedling)
                  raise ArgumentError, 'seedling must be a Seedling instance'
                end

                if @plants.size >= Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::MAX_PLANTS
                  return { planted: false, reason: :greenhouse_full,
capacity: Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::MAX_PLANTS }
                end

                @plants << seedling
                { planted: true, id: seedling.id, total_plants: @plants.size }
              end

              def adjust_conditions(temperature: nil, humidity: nil, light_level: nil, **)
                @temperature  = temperature.clamp(0.0, 50.0)  if temperature
                @humidity     = humidity.clamp(0.0, 1.0)      if humidity
                @light_level  = light_level.clamp(0.0, 1.0) if light_level

                {
                  temperature: @temperature,
                  humidity:    @humidity,
                  light_level: @light_level,
                  quality:     environment_quality.round(10)
                }
              end

              def cycle_season!
                current_index = Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Greenhouse::SEASON_CYCLE.index(@season)
                @season = Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Greenhouse::SEASON_CYCLE[(current_index + 1) % Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Greenhouse::SEASON_CYCLE.size]
                @cycles_completed += 1
                { season: @season, cycle: @cycles_completed }
              end

              def environment_quality
                temp_score = score_condition(@temperature, Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::IDEAL_TEMPERATURE[0],
                                             Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::IDEAL_TEMPERATURE[1], 0.0, 50.0)
                humidity_score = score_condition(@humidity, Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::IDEAL_HUMIDITY[0],
                                                 Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::IDEAL_HUMIDITY[1], 0.0, 1.0)
                light_score = score_condition(@light_level, Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::IDEAL_LIGHT[0],
                                              Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::IDEAL_LIGHT[1], 0.0, 1.0)

                (temp_score * Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::CONDITION_WEIGHTS[:temperature]) +
                  (humidity_score * Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::CONDITION_WEIGHTS[:humidity]) +
                  (light_score    * Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::CONDITION_WEIGHTS[:light])
              end

              def harvest_blooms
                bloomed, remaining = @plants.partition { |p| p.growth_stage == Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::HARVESTABLE_STAGE }
                @plants = remaining
                bloomed.map(&:to_h)
              end

              def condition_snapshot
                {
                  temperature:    @temperature,
                  humidity:       @humidity,
                  light_level:    @light_level,
                  season:         @season,
                  quality:        environment_quality.round(10),
                  temp_label:     label_for(:temperature, @temperature),
                  humidity_label: label_for(:humidity, @humidity),
                  light_label:    label_for(:light, @light_level)
                }
              end

              def active_plants
                @plants.reject { |p| p.growth_stage == :bloom }
              end

              def score_condition(value, ideal_min, ideal_max, abs_min, abs_max)
                return 1.0 if value.between?(ideal_min, ideal_max)

                if value < ideal_min
                  distance = ideal_min - value
                  1.0 - (distance / (ideal_min - abs_min + 0.001)).clamp(0.0, 1.0)
                else
                  distance = value - ideal_max
                  1.0 - (distance / (abs_max - ideal_max + 0.001)).clamp(0.0, 1.0)
                end
              end

              def label_for(condition, value)
                Legion::Extensions::Agentic::Imagination::Greenhouse::Helpers::Constants::CONDITION_LABELS[condition].each do |range, label|
                  return label if range.cover?(value)
                end
                :unknown
              end
            end
          end
        end
      end
    end
  end
end
