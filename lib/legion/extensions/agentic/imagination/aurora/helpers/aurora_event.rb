# frozen_string_literal: true

require 'securerandom'
require 'time'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Aurora
          module Helpers
            class AuroraEvent
              include Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants

              attr_reader :id, :aurora_type, :domain, :contributing_subsystems, :harmony_score, :created_at
              attr_accessor :luminosity

              def initialize(aurora_type:, domain:, contributing_subsystems:, luminosity:, harmony_score:, **)
                @id                     = SecureRandom.uuid
                @aurora_type            = aurora_type
                @domain                 = domain
                @contributing_subsystems = Array(contributing_subsystems).map(&:to_sym)
                @luminosity             = luminosity.clamp(0.0, 1.0)
                @harmony_score          = harmony_score.clamp(0.0, 1.0)
                @created_at             = Time.now.utc
              end

              def fade!
                @luminosity = (@luminosity - Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::LUMINOSITY_DECAY).round(10).clamp(0.0, 1.0)
              end

              def brilliant?
                @luminosity > Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::BRILLIANCE_THRESHOLD
              end

              def faint?
                @luminosity < Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::FAINT_THRESHOLD
              end

              def harmonious?
                @harmony_score > Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::HARMONY_THRESHOLD
              end

              def multi_source?
                @contributing_subsystems.size > 2
              end

              def spectral_color
                colors = Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::SPECTRAL_COLORS
                index = (@luminosity * (colors.size - 1)).round
                colors[index.clamp(0, colors.size - 1)]
              end

              def luminosity_label
                Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants.label_for(@luminosity, Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::LUMINOSITY_LABELS)
              end

              def harmony_label
                Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants.label_for(@harmony_score, Legion::Extensions::Agentic::Imagination::Aurora::Helpers::Constants::HARMONY_LABELS)
              end

              def to_h
                {
                  id:                      @id,
                  aurora_type:             @aurora_type,
                  domain:                  @domain,
                  contributing_subsystems: @contributing_subsystems,
                  luminosity:              @luminosity,
                  harmony_score:           @harmony_score,
                  spectral_color:          spectral_color,
                  luminosity_label:        luminosity_label,
                  harmony_label:           harmony_label,
                  brilliant:               brilliant?,
                  faint:                   faint?,
                  harmonious:              harmonious?,
                  multi_source:            multi_source?,
                  created_at:              @created_at.iso8601
                }
              end
            end
          end
        end
      end
    end
  end
end
