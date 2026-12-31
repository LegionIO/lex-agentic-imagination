# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Creativity
          module Helpers
            module Ideation
              include Legion::Logging::Helper

              def creative_engine
                @creative_engine ||= Legion::Extensions::Agentic::Imagination::Creativity::Helpers::CreativeEngine.new
              end

              def harvest_seeds(tick_results)
                seeds = []
                seeds += extract_key_concepts(tick_results.dig(:memory_retrieval, :domains) || [])
                seeds += extract_key_concepts(tick_results.dig(:attention, :focus_domain) ? [tick_results.dig(:attention, :focus_domain)] : [])
                seeds += extract_key_concepts(tick_results.dig(:prediction_engine, :active_domains) || [])
                seeds += extract_key_concepts(tick_results.dig(:volition, :current_domain) ? [tick_results.dig(:volition, :current_domain)] : [])
                seeds.uniq
              end

              def extract_key_concepts(domains)
                Array(domains).map { |d| d.to_s.split(/\W+/) }.flatten.map(&:to_sym).reject { |s| s.to_s.empty? }
              end

              def adoption_rate(adopted, discarded)
                total = adopted.size + discarded.size
                return 0.0 if total.zero?

                (adopted.size.to_f / total).round(4)
              end

              def mode_breakdown(store)
                Legion::Extensions::Agentic::Imagination::Creativity::Helpers::Constants::CREATIVITY_MODES.to_h do |mode|
                  [mode, store.ideas.count { |i| i.mode == mode }]
                end
              end

              def average_quality(store)
                scored = store.ideas.select { |i| %i[evaluated adopted discarded].include?(i.state) }
                return 0.0 if scored.empty?

                (scored.sum(&:composite_quality) / scored.size.to_f).round(4)
              end
            end
          end
        end
      end
    end
  end
end
