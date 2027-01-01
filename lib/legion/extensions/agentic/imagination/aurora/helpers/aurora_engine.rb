# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Aurora
          module Helpers
            class AuroraEngine
              include Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants

              def initialize
                @events = []
                @spectral_bands = {}
              end

              def detect_aurora(type:, domain:, contributing_subsystems:, luminosity:, harmony_score:, **)
                return nil unless Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::AURORA_TYPES.include?(type.to_sym)
                return nil unless Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::DOMAINS.include?(domain.to_sym)

                event = Legion::Extensions::Agentic::Imagination::Aurora::Helpers::AuroraEvent.new(
                  aurora_type:             type,
                  domain:                  domain,
                  contributing_subsystems: contributing_subsystems,
                  luminosity:              luminosity,
                  harmony_score:           harmony_score
                )

                prune_events if @events.size >= Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::MAX_EVENTS

                @events << event
                register_in_band(event)
                event
              end

              def fade_all!
                @events.each(&:fade!)
              end

              def brilliant_events
                @events.select(&:brilliant?)
              end

              def harmonious_events
                @events.select(&:harmonious?)
              end

              def events_by_domain(domain)
                @events.select { |e| e.domain == domain.to_sym }
              end

              def events_by_type(type)
                @events.select { |e| e.aurora_type == type.to_sym }
              end

              def spectral_distribution
                Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::AURORA_TYPES.each_with_object({}) do |type, dist|
                  band = @spectral_bands[type]
                  dist[type] = band ? band.intensity : 0.0
                end
              end

              def overall_luminosity
                return 0.0 if @events.empty?

                total = @events.sum(&:luminosity).round(10)
                (total / @events.size).round(10)
              end

              def overall_harmony
                return 0.0 if @events.empty?

                total = @events.sum(&:harmony_score).round(10)
                (total / @events.size).round(10)
              end

              def aurora_frequency
                @events.size
              end

              def most_brilliant(limit: 5, **)
                @events.sort_by { |e| -e.luminosity }.first(limit)
              end

              def active_bands
                @spectral_bands.values.select(&:active?)
              end

              def aurora_report
                {
                  total_events:          @events.size,
                  overall_luminosity:    overall_luminosity,
                  overall_harmony:       overall_harmony,
                  brilliant_count:       brilliant_events.size,
                  harmonious_count:      harmonious_events.size,
                  active_band_count:     active_bands.size,
                  spectral_distribution: spectral_distribution,
                  luminosity_label:      Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants.label_for(overall_luminosity, Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::LUMINOSITY_LABELS),
                  harmony_label:         Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants.label_for(overall_harmony, Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::HARMONY_LABELS)
                }
              end

              def events
                @events.dup
              end

              def register_in_band(event)
                type = event.aurora_type
                @spectral_bands[type] ||= Legion::Extensions::Agentic::Imagination::Aurora::Helpers::SpectralBand.new(aurora_type: type)
                @spectral_bands[type].add_event(event)
              end

              def prune_events
                faint = @events.select(&:faint?)
                to_remove = faint.size.positive? ? faint : [@events.first]
                to_remove.each { |e| @events.delete(e) }
              end
            end
          end
        end
      end
    end
  end
end
