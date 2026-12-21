# frozen_string_literal: true

require 'legion/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        extend Legion::Settings::Helper

        def self.default_settings(**)
          {
            dream: {
              agenda_max_items:                  5,
              association_walk_hops:             12,
              association_novelty_threshold:     0.65,
              consolidation_candidate_threshold: 5,
              contradiction_resolution_strategy: :recency_weighted,
              contradiction_valence_threshold:   0.3,
              contradiction_resolution_margin:   0.1,
              partition_ttl:                     604_800,
              journal_enabled:                   true,
              journal_directory:                 'logs/dreams'
            }
          }
        end
      end
    end
  end
end

# Direct Dream clients run before the host builds the nested extensions.
Legion::Settings.get.load_module_settings(
  extensions: { agentic: { imagination: Legion::Extensions::Agentic::Imagination.default_settings } }
)
