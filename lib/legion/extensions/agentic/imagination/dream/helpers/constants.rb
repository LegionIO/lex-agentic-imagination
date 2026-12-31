# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module Constants
              LLM_AGENDA_ITEM_TYPES = %i[unresolved surfacing curious corrective].freeze
              AGENDA_ITEM_TYPES = [*Legion::Extensions::Agentic::Imagination::Dream::Helpers::Constants::LLM_AGENDA_ITEM_TYPES, :architectural_gap].freeze

              DREAM_CYCLE_PHASES = %i[
                memory_audit
                association_walk
                contradiction_resolution
                identity_entropy_check
                agenda_formation
                consolidation_commit
                knowledge_promotion
                dream_reflection
                dream_narration
              ].freeze
            end
          end
        end
      end
    end
  end
end
