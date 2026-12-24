# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module Agenda
              extend Legion::Logging::Helper

              module_function

              def build_from_phases(unresolved_traces: [], contradictions: [], walk_results: [], entropy: {}, **)
                now   = Time.now.utc

                items = Array(unresolved_traces).map do |trace|
                  {
                    type:       :unresolved,
                    content:    { trace_id: trace[:trace_id] },
                    weight:     trace[:emotional_intensity],
                    created_at: now
                  }
                end

                Array(contradictions).each do |contradiction|
                  next unless contradiction[:resolution] == :unresolvable

                  items << {
                    type:       :surfacing,
                    content:    { trace_ids: contradiction[:trace_ids], domain: contradiction[:domain] },
                    weight:     Legion::Extensions::Agentic::Imagination.settings[:dream][:surfacing_weight],
                    created_at: now
                  }
                end

                Array(walk_results).each do |result|
                  items << {
                    type:       :curious,
                    content:    { trace_id: result[:trace_id], path: result[:path] },
                    weight:     result[:novelty_score],
                    created_at: now
                  }
                end

                if entropy[:classification] == :high_entropy && entropy[:trend] == :rising
                  items << {
                    type:       :corrective,
                    content:    { classification: entropy[:classification], trend: entropy[:trend] },
                    weight:     entropy[:entropy],
                    created_at: now
                  }
                end

                log.debug { "action=mechanical_agenda items=#{items.size} categories=#{items.map { |item| item[:type] }.tally}" }
                items
              end

              def to_semantic_traces(agenda_items:, partition_id: nil, journal_scope: nil, **)
                log.debug { "action=stage_semantic_traces items=#{agenda_items.size} categories=#{agenda_items.map { |row| row[:type] }.tally}" }
                agenda_items.map do |item|
                  payload = item[:content].merge(dream_agenda: item[:type])
                  payload[:dream_scope] = journal_scope if journal_scope
                  Legion::Extensions::Agentic::Memory::Trace::Helpers::Trace.new_trace(
                    type:                :semantic,
                    content_payload:     payload,
                    partition_id:        partition_id,
                    emotional_intensity: item[:weight],
                    domain_tags:         ["dream:#{item[:type]}"],
                    origin:              :direct_experience
                  )
                end
              end
            end
          end
        end
      end
    end
  end
end
