# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/genesis/helpers/concept_formation'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Genesis
          module Runners
            module Genesis
              include Legion::Logging::Helper

              extend self

              include Legion::Extensions::Agentic::Imagination::Genesis::Helpers::ConceptFormation

              def plant_seed(raw_material:, domain:, engine: nil,
                             germination_potential: Legion::Extensions::Agentic::Imagination::Genesis::Helpers::Constants::DEFAULT_GERMINATION,
                             novelty_score: 0.0, viability: 0.0, **)
                e      = engine || default_engine
                result = e.plant(raw_material: raw_material, domain: domain,
                                 germination_potential: germination_potential,
                                 novelty_score: novelty_score, viability: viability)
                log.info { "action=plant_seed success=#{result[:planted]}" }
                { success: result[:planted], **result }
              end

              def germinate_seed(seed_id:, engine: nil, boost: Legion::Extensions::Agentic::Imagination::Genesis::Helpers::Constants::GERMINATION_BOOST, **)
                e      = engine || default_engine
                result = e.germinate(seed_id: seed_id, boost: boost)
                log.info { "action=germinate_seed success=#{result[:germinated]}" }
                { success: result[:germinated], **result }
              end

              def birth_concept(seed_id:, name:, definition:, engine: nil, **)
                e      = engine || default_engine
                result = e.birth(seed_id: seed_id, name: name, definition: definition)
                log.info { "action=birth_concept success=#{result[:birthed]}" }
                { success: result[:birthed], **result }
              end

              def nurture_concept(concept_id:, engine: nil, boost: Legion::Extensions::Agentic::Imagination::Genesis::Helpers::Constants::MATURITY_BOOST, **)
                e      = engine || default_engine
                result = e.nurture(concept_id: concept_id, boost: boost)
                log.info { "action=nurture_concept success=#{result[:nurtured]}" }
                { success: result[:nurtured], **result }
              end

              def prune_seed(seed_id:, engine: nil, **)
                e      = engine || default_engine
                result = e.prune(seed_id: seed_id)
                log.info { "action=prune_seed success=#{result[:pruned]}" }
                { success: result[:pruned], **result }
              end

              def cross_pollinate(seed_id_a:, seed_id_b:, engine: nil, **)
                e      = engine || default_engine
                result = e.cross_pollinate(seed_id_a: seed_id_a, seed_id_b: seed_id_b)
                log.info { "action=cross_pollinate success=#{result[:cross_pollinated]}" }
                { success: result[:cross_pollinated], **result }
              end

              def adopt_concept(concept_id:, engine: nil, **)
                e      = engine || default_engine
                result = e.adopt_concept(concept_id: concept_id)
                log.info { "action=adopt_concept success=#{result[:adopted]}" }
                { success: result[:adopted], **result }
              end

              def concept_fitness(concept_id:, engine: nil, **)
                e      = engine || default_engine
                result = e.concept_fitness(concept_id: concept_id)
                log.debug { "action=concept_fitness success=#{result[:found]}" }
                { success: result[:found], **result }
              end

              def novelty_landscape(engine: nil, **)
                e         = engine || default_engine
                landscape = e.novelty_landscape
                log.debug { 'action=novelty_landscape status=completed' }
                { success: true, **landscape }
              end

              def genesis_rate(engine: nil, **)
                e      = engine || default_engine
                result = e.genesis_rate
                log.debug { 'action=genesis_rate status=completed' }
                { success: true, **result }
              end

              def most_adopted(engine: nil, **)
                e       = engine || default_engine
                concept = e.most_adopted
                log.debug { "action=most_adopted found=#{!concept.nil?}" }
                { success: true, concept: concept }
              end

              def orphan_concepts(engine: nil, **)
                e       = engine || default_engine
                orphans = e.orphan_concepts
                log.debug { "action=orphan_concepts count=#{orphans.size}" }
                { success: true, orphans: orphans, count: orphans.size }
              end

              def genesis_report(engine: nil, **)
                e      = engine || default_engine
                report = e.genesis_report
                log.debug { 'action=genesis_report status=completed' }
                { success: true, **report }
              end

              include Legion::Extensions::Helpers::Lex if defined?(Legion::Extensions::Helpers::Lex)
            end
          end
        end
      end
    end
  end
end
