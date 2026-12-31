# frozen_string_literal: true

require 'securerandom'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Liminal
          module Helpers
            class ThresholdCrossing
              include Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants

              attr_reader :id, :origin, :destination, :domain, :phase,
                          :ambiguity, :creative_potential, :progress,
                          :quality, :created_at, :ticks_in_liminal
              attr_accessor :status

              def initialize(origin:, destination:, domain: :general,
                             ambiguity: Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::DEFAULT_AMBIGUITY, **)
                @id = SecureRandom.uuid
                @origin = valid_state(origin, Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::ORIGIN_STATES)
                @destination = valid_state(destination, Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::DESTINATION_STATES)
                @domain = domain.to_sym
                @ambiguity = ambiguity.to_f.clamp(0.0, 1.0).round(10)
                @creative_potential = compute_creative_potential
                @progress = 0.0
                @phase = :separation
                @quality = :ambiguous
                @status = :active
                @ticks_in_liminal = 0
                @created_at = Time.now
              end

              def advance!
                return self if @status == :completed

                @ticks_in_liminal += 1
                @progress = (@progress + Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::CRYSTALLIZATION_RATE).clamp(0.0, 1.0).round(10)
                update_phase!
                update_ambiguity!
                @creative_potential = compute_creative_potential
                self
              end

              def dissolve!
                @ambiguity = (@ambiguity + Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::DISSOLUTION_RATE).clamp(0.0, 1.0).round(10)
                @creative_potential = compute_creative_potential
                @quality = :dissolving
                self
              end

              def crystallize!
                @ambiguity = (@ambiguity - Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::AMBIGUITY_RESOLUTION).clamp(0.0,
                                                                                                                                              1.0).round(10)
                @progress = (@progress + Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::CRYSTALLIZATION_RATE).clamp(0.0, 1.0).round(10)
                @quality = :crystallizing
                update_phase!
                self
              end

              def complete!
                @status = :completed
                @phase = :incorporation
                @progress = 1.0
                @ambiguity = 0.0
                @quality = :crystallizing
                self
              end

              def liminal? = @phase == :margin && @status == :active
              def separated? = @phase == :separation
              def incorporated? = @status == :completed
              def peak_liminality? = @ambiguity >= Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::LIMINAL_PEAK
              def fertile? = @creative_potential >= Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::CREATIVE_POTENTIAL_PEAK

              def ambiguity_label
                Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants.label_for(
                  Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::AMBIGUITY_LABELS, @ambiguity
                )
              end

              def potential_label
                Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants.label_for(
                  Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::POTENTIAL_LABELS, @creative_potential
                )
              end

              def progress_label
                Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants.label_for(
                  Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::PROGRESS_LABELS, @progress
                )
              end

              def to_h
                {
                  id:                 @id,
                  origin:             @origin,
                  destination:        @destination,
                  domain:             @domain,
                  phase:              @phase,
                  ambiguity:          @ambiguity,
                  creative_potential: @creative_potential,
                  progress:           @progress,
                  quality:            @quality,
                  status:             @status,
                  ticks_in_liminal:   @ticks_in_liminal,
                  liminal:            liminal?,
                  peak_liminality:    peak_liminality?,
                  fertile:            fertile?,
                  ambiguity_label:    ambiguity_label,
                  potential_label:    potential_label,
                  progress_label:     progress_label,
                  created_at:         @created_at.iso8601
                }
              end

              def compute_creative_potential
                peak_dist = (@ambiguity - Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::CREATIVE_POTENTIAL_PEAK).abs
                (1.0 - peak_dist).clamp(0.0, 1.0).round(10)
              end

              def update_phase!
                if @progress >= Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::INCORPORATION_THRESHOLD
                  @phase = :incorporation
                  complete!
                elsif @progress >= Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::SEPARATION_THRESHOLD
                  @phase = :margin
                end
              end

              def update_ambiguity!
                if @phase == :margin
                  @ambiguity = (@ambiguity + Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::AMBIGUITY_GROWTH).clamp(0.0, 1.0).round(10)
                elsif @phase == :incorporation
                  @ambiguity = (@ambiguity - Legion::Extensions::Agentic::Imagination::Liminal::Helpers::Constants::AMBIGUITY_RESOLUTION).clamp(0.0,
                                                                                                                                                1.0).round(10)
                end
              end

              def valid_state(state, list)
                sym = state.to_sym
                list.include?(sym) ? sym : list.first
              end
            end
          end
        end
      end
    end
  end
end
