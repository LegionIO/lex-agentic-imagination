# frozen_string_literal: true

require 'legion/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        extend Legion::Settings::Helper

        def self.default_settings(**)
          {
            alchemy:             { decay_interval: 120 },
            aurora:              { decay_interval: 60 },
            creativity:          { maintenance_interval: 30 },
            embodied_simulation: { maintenance_interval: 60 },
            greenhouse:          { maintenance_interval: 120 },
            prospection:         { decay_interval: 300 },
            dream:               {
              cycle_interval: 300, agenda_max_items: 5, growth_reserve: 1,
              contradiction_pair_limit: 3, surfacing_weight: 0.7,
              association_walk_hops: 12, association_novelty_threshold: 0.65, association_depth_weight: 0.4,
              promotion_novelty_threshold: 0.8, consolidation_candidate_threshold: 5,
              unresolved:                        {
                episodic_intensity: 0.5, low_confidence: 0.4, high_intensity: 0.6,
                negative_valence: -0.3, negative_max_reinforcements: 1
              },
              contradiction_resolution_strategy: :recency_weighted,
              contradiction_valence_threshold:   0.3,
              contradiction_resolution_margin:   0.1,
              contradiction_strength_change:     0.1,
              contradiction_recency_weights:     { recency_weighted: 0.6, intensity_weighted: 0.3, balanced: 0.5 },
              partition_ttl:                     604_800,
              journal_enabled:                   true, journal_item_bytes: 16_384,
              combine_agenda_and_journal:        true, recover_rejected_reply: true,
              journal_directory:                 'logs/dreams',
              compaction:                        {
                enabled: true, batch_size: 8, min_batch_size: 2, max_batches_per_cycle: 2,
                max_summaries_per_batch: 3, source_bytes: nil, prompt_bytes: nil,
                summary_bytes: 4096, max_output_tokens: nil, context_limit: 3
              },
              context:                           {
                trace_limit: 64, history_limit: 12, selection_window: 24, recent_limit: 16, previous_checks_limit: 5,
                trace_bytes: nil, history_bytes: nil, prompt_bytes: 860_000, max_output_tokens: 32_768,
                half_life_seconds: 86_400, weights: { relevance: 0.45, recency: 0.25, novelty: 0.30 }
              }
            },
            mental_simulation:   {
              maintenance_interval: 300,
              max_simulations: 100, max_steps_per_sim: 50, max_history: 500, report_limit: 5,
              default_predicted_outcome: :success, default_confidence: 0.5, default_risk: 0.1,
              min_confidence: 0.5, risk_threshold: 0.6, abort_confidence: 0.7
            },
            time_travel:         {
              maintenance_interval: 60,
              max_journeys: 50, max_waypoints_per_journey: 20, max_history: 200, report_limit: 5,
              default_perspective: :field, default_vividness: 0.5, default_confidence: 0.5, default_emotional_charge: 0.0,
              vividness_floor: 0.1, vividness_decay: 0.015, construction_error_rate: 0.1, temporal_discount: 0.02,
              emotional_threshold: 0.5, distant_after_days: 365
            }
          }
        end
      end
    end
  end
end

# Direct clients can run before the host builds the nested extensions.
Legion::Settings.get.load_module_settings(
  extensions: { agentic: { imagination: Legion::Extensions::Agentic::Imagination.default_settings } }
)
