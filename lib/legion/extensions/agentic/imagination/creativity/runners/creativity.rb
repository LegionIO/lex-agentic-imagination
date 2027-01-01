# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/creativity/helpers/ideation'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Creativity
          module Runners
            module Creativity
              include Legion::Logging::Helper

              extend self

              include Legion::Extensions::Agentic::Imagination::Creativity::Helpers::Ideation
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def creative_tick(tick_results: {}, **)
                seeds = harvest_seeds(tick_results)
                creative_engine.idea_store.ingest_seeds(seeds) if seeds.any?

                emerged = creative_engine.incubate
                store   = creative_engine.idea_store

                log.info do
                  "[creativity] tick: seeds=#{seeds.size} emerged=#{emerged.size} " \
                    "active=#{store.active_count} potential=#{creative_engine.creative_potential.round(3)}"
                end

                {
                  emerged_count:      emerged.size,
                  active_count:       store.active_count,
                  seeds_ingested:     seeds.size,
                  creative_potential: creative_engine.creative_potential.round(4),
                  emerged_ideas:      emerged.map(&:to_h)
                }
              end

              def diverge(prompt:, count: 5, **)
                ideas = creative_engine.diverge(prompt: prompt, count: count)

                log.info do
                  "[creativity] diverge: prompt_bytes=#{prompt.to_s.bytesize} count=#{ideas.size} " \
                    "potential=#{creative_engine.creative_potential.round(3)}"
                end

                {
                  mode:      :divergent,
                  prompt:    prompt,
                  ideas:     ideas.map(&:to_h),
                  count:     ideas.size,
                  potential: creative_engine.creative_potential.round(4)
                }
              end

              def blend_concepts(concept_a:, concept_b:, **)
                result = creative_engine.blend(concept_a: concept_a, concept_b: concept_b)

                if result[:status] == :ok
                  log.info do
                    "[creativity] blend: novelty=#{result[:idea].novelty_score.round(3)}"
                  end
                  {
                    status:    :ok,
                    mode:      :combinational,
                    idea:      result[:idea].to_h,
                    potential: creative_engine.creative_potential.round(4)
                  }
                else
                  log.info { "[creativity] blend rejected: #{result[:message]}" }
                  result
                end
              end

              def evaluate_ideas(**)
                emerged = creative_engine.idea_store.by_state(:emerged)
                ranked  = creative_engine.converge(ideas: emerged)

                log.debug { "[creativity] evaluate: #{ranked.size} ideas ranked" }

                {
                  evaluated_count: ranked.size,
                  ideas:           ranked.map(&:to_h),
                  best:            ranked.first&.to_h
                }
              end

              def adopt_idea(idea_id:, **)
                idea = creative_engine.idea_store.ideas.find { |i| i.id == idea_id }

                unless idea
                  log.info { "[creativity] adopt: idea_id=#{idea_id} not found" }
                  return { status: :not_found, idea_id: idea_id }
                end

                if idea.adopt!
                  log.info { "[creativity] adopt: idea_id=#{idea_id} adopted" }
                  { status: :adopted, idea: idea.to_h }
                else
                  log.info { "[creativity] adopt: idea_id=#{idea_id} state=#{idea.state} not adoptable" }
                  { status: :not_adoptable, idea_id: idea_id, current_state: idea.state }
                end
              end

              def creative_status(**)
                store  = creative_engine.idea_store
                best   = store.best_ideas(limit: 3)

                log.debug do
                  "[creativity] status: potential=#{creative_engine.creative_potential.round(3)} " \
                    "active=#{store.active_count}"
                end

                {
                  creative_potential: creative_engine.creative_potential.round(4),
                  active_count:       store.active_count,
                  seed_buffer:        store.seed_buffer,
                  best_ideas:         best.map(&:to_h),
                  stats:              store.stats
                }
              end

              def creativity_stats(**)
                store = creative_engine.idea_store
                log.debug { '[creativity] stats' }

                adopted   = store.by_state(:adopted)
                discarded = store.by_state(:discarded)

                {
                  creative_potential: creative_engine.creative_potential.round(4),
                  total_ideas:        store.ideas.size,
                  active_count:       store.active_count,
                  adopted_count:      adopted.size,
                  discarded_count:    discarded.size,
                  adoption_rate:      adoption_rate(adopted, discarded),
                  modes:              mode_breakdown(store),
                  average_quality:    average_quality(store),
                  tick_count:         store.tick_count,
                  seed_buffer_size:   store.seed_buffer.size
                }
              end
            end
          end
        end
      end
    end
  end
end
