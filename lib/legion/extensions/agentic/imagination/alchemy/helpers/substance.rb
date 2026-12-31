# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Alchemy
          module Helpers
            class Substance
              attr_reader :id, :element_type, :domain, :content,
                          :stage, :discovered_at, :transmutation_count
              attr_accessor :purity, :potency

              def initialize(element_type:, domain:, content:,
                             purity: nil, potency: nil, **)
                validate_type!(element_type)
                assign_core(element_type, domain, content)
                assign_metadata(purity, potency)
              end

              def advance_stage!
                idx = Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants::STAGES.index(@stage)
                return self if idx >= Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants::STAGES.size - 1

                @stage = Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants::STAGES[idx + 1]
                @purity = (@purity + Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants::TRANSMUTATION_RATE).clamp(0.0, 1.0).round(10)
                @transmutation_count += 1
                self
              end

              def decay!(rate: Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants::SUBSTANCE_DECAY, **)
                @potency = (@potency - rate.abs).clamp(0.0, 1.0).round(10)
                self
              end

              def catalyze!(multiplier: Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants::CATALYST_MULTIPLIER, **)
                boost = Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants::TRANSMUTATION_RATE * multiplier
                @purity = (@purity + boost).clamp(0.0, 1.0).round(10)
                @potency = (@potency + (boost * 0.5)).clamp(0.0, 1.0).round(10)
                @transmutation_count += 1
                self
              end

              def prima_materia?
                @stage == :nigredo && @purity < 0.2
              end

              def gold?
                @stage == :rubedo && @purity >= 0.8
              end

              def inert?
                @potency < 0.1
              end

              def purity_label
                Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants.label_for(
                  Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants::PURITY_LABELS, @purity
                )
              end

              def potency_label
                Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants.label_for(
                  Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants::POTENCY_LABELS, @potency
                )
              end

              def stage_label
                Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants::STAGE_LABELS.fetch(@stage, 'unknown')
              end

              def to_h
                {
                  id:                  @id,
                  element_type:        @element_type,
                  domain:              @domain,
                  content:             @content,
                  stage:               @stage,
                  stage_label:         stage_label,
                  purity:              @purity,
                  purity_label:        purity_label,
                  potency:             @potency,
                  potency_label:       potency_label,
                  transmutation_count: @transmutation_count,
                  discovered_at:       @discovered_at,
                  prima_materia:       prima_materia?,
                  gold:                gold?,
                  inert:               inert?
                }
              end

              def assign_core(element_type, domain, content)
                @id           = SecureRandom.uuid
                @element_type = element_type.to_sym
                @domain       = domain.to_sym
                @content      = content.to_s
              end

              def assign_metadata(purity, potency)
                @stage               = :nigredo
                @purity              = (purity || 0.1).to_f.clamp(0.0, 1.0).round(10)
                @potency             = (potency || 0.5).to_f.clamp(0.0, 1.0).round(10)
                @transmutation_count = 0
                @discovered_at       = Time.now.utc
              end

              def validate_type!(val)
                return if Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants::ELEMENT_TYPES.include?(val.to_sym)

                raise ArgumentError,
                      "unknown element type: #{val.inspect}; " \
                      "must be one of #{Legion::Extensions::Agentic::Imagination::Alchemy::Helpers::Constants::ELEMENT_TYPES.inspect}"
              end
            end
          end
        end
      end
    end
  end
end
