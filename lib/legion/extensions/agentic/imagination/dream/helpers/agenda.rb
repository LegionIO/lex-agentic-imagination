# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/dream/helpers/evidence'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module Agenda
              extend Legion::Logging::Helper

              extend self

              def build_from_phases(unresolved_traces: [], contradictions: [], walk_results: [], entropy: {}, **context)
                now   = Time.now.utc

                items = Array(unresolved_traces).map do |trace|
                  {
                    type:       :unresolved,
                    content:    { trace_id: trace[:trace_id], interpretation: true }.merge(unresolved_lineage(trace: trace, context: context)),
                    weight:     trace[:emotional_intensity],
                    created_at: now
                  }
                end

                Array(contradictions).each do |contradiction|
                  next unless contradiction[:resolution] == :unresolvable

                  items << {
                    type:       :surfacing,
                    content:    { trace_ids: contradiction[:trace_ids], domain: contradiction[:domain], interpretation: true }
                                  .merge(phase_lineage(row: contradiction, ids: contradiction[:trace_ids])),
                    weight:     Legion::Extensions::Agentic::Imagination.settings[:dream][:surfacing_weight],
                    created_at: now
                  }
                end

                Array(walk_results).each do |result|
                  items << {
                    type:       :curious,
                    content:    { trace_id: result[:trace_id], path: result[:path], interpretation: true }
                                  .merge(phase_lineage(row: result, ids: result[:path], path: result[:path])),
                    weight:     result[:novelty_score],
                    created_at: now
                  }
                end

                if entropy[:classification] == :high_entropy && entropy[:trend] == :rising
                  items << {
                    type:       :corrective,
                    content:    { classification: entropy[:classification], trend: entropy[:trend], interpretation: true },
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
                  payload = item[:content].merge(dream_agenda: item[:type], interpretation: true)
                  basis = payload[:basis]
                  payload.delete(:basis) unless Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.valid_basis?(basis: basis) &&
                                                basis.any? && basis.uniq.size <= 6
                  payload[:dream_scope] = journal_scope if journal_scope
                  Legion::Extensions::Agentic::Memory::Trace::Helpers::Trace.new_trace(
                    type:                :semantic,
                    content_payload:     payload,
                    partition_id:        partition_id,
                    emotional_intensity: item[:weight],
                    domain_tags:         ["dream:#{item[:type]}"],
                    origin:              :derived_summary
                  )
                end
              end

              def unresolved_lineage(trace:, context:, **)
                projection = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.observation(trace: trace)
                sources = Array(context[:source_occurrences]).select do |row|
                  row[:field] == :observations && row[:text] == projection&.fetch(:evidence)
                end
                unless sources.any? { |row| row[:trace_ids].include?(trace[:trace_id]) }
                  sources = [Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.source_occurrence(trace: trace)].compact
                end
                Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.source_lineage(occurrences: sources)
              end

              def phase_lineage(row:, ids:, path: nil, **)
                sources = Array(row[:source_occurrences])
                sources = [] unless sources.flat_map { |source| source[:trace_ids] } == ids
                paths = path && sources.any? ? [path.dup] : []
                Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.source_lineage(occurrences: sources, paths: paths)
              end
            end
          end
        end
      end
    end
  end
end
