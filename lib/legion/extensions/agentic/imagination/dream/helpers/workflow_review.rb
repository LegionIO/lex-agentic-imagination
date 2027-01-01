# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module WorkflowReview
              include Legion::Logging::Helper

              def unmeasured_identity(reason:, **)
                log.debug { "action=identity_entropy status=skipped reason=#{reason}" }
                { status: :skipped, meaningful: false, reason: reason, entropy: nil, classification: nil, trend: nil, in_range: nil }
              end

              def selected_workflow_check?(review:, evidence:, chosen:, **)
                return false unless chosen && evidence[:questions] == [chosen]

                proposal = review[:proposal]
                return proposal.values_at(:field, :index) == [:questions, 0] if proposal.is_a?(Hash)

                review[:reflection] == chosen
              end

              def contradiction_verdict(trace_ids:, store:, strategy:, **)
                trace_a, trace_b = trace_ids.map { |id| store.trace(trace_id: id) }
                return unless trace_a && trace_b

                Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.resolve_contradiction(
                  trace_a: trace_a, trace_b: trace_b, strategy: strategy
                )
              end

              def select_review!(data:, dreams:, **)
                return :agenda unless data[:new_evidence_count].zero? && dreams.agenda.empty?

                capacity = Legion::Extensions::Agentic::Imagination.settings[:dream][:agenda_max_items]
                data.merge!(evidence: [], partner_context: [], unresolved_traces: [], signatures: [], source_ids: [])
                items = review_growth!(limit: capacity, data: data, technical: true)
                data[:growth_items] = items.select { |item| item.dig(:content, :evidence) }
                if data[:growth_items].empty? && Array(data[:verified_outcomes]).empty?
                  return :compact if data[:compact] && !data[:identity_observations]

                  data[:empty_review] = true
                  log.debug { 'action=review_growth status=skipped reason=no_current_observations' }
                  return :empty
                end
                log.info { "action=review_growth status=selected findings=#{data[:growth_items].size} recoveries=#{Array(data[:verified_outcomes]).size}" }
                :growth
              end

              def proposal_capacity(data:, gaps:, remaining:, reserve:, **)
                raise ArgumentError, 'invalid dream growth_reserve' unless reserve.is_a?(Integer) && reserve >= 0

                measured = gaps.count { |gap| gap.dig(:content, :evidence) }
                return 0 if data.key?(:growth_items)

                # Retain at least one place for the current work.
                remaining - [reserve, measured, remaining - 1].min
              end

              def propose_checks(data:, retained:, limit:, **)
                return [[], false] if limit.zero?

                inputs = { unresolved_traces: Array(data[:unresolved_traces]), contradictions: Array(data[:contradictions]),
                           walk_results: Array(data[:walk_results]), entropy: data[:entropy] || {} }
                if Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?
                  config = Legion::Extensions::Agentic::Imagination.settings[:dream]
                  context = data.slice(:evidence, :source_occurrences, :compactions, :partner_context, :previous_narrations, :previous_checks,
                                       :verified_outcomes)
                  context[:include_journal] = config[:journal_enabled] && config[:combine_agenda_and_journal] && !data[:journal_scope].nil?
                  context[:agenda_snapshot] = retained
                  items = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.synthesize_agenda(
                    **inputs, context: context, limit: limit
                  ) { |narrative| data[:combined_narrative] = narrative }
                  return [items, true] if items
                end

                [Legion::Extensions::Agentic::Imagination::Dream::Helpers::Agenda.build_from_phases(**inputs, source_occurrences: data[:source_occurrences]),
                 false]
              end

              def review_growth!(limit:, data:, technical: false, queued: [], **)
                return [] unless limit.positive? && defined?(Legion::Extensions::MindGrowth::Runners::DreamIdeation)

                result = Legion::Extensions::MindGrowth::Runners::DreamIdeation.dream_agenda_items
              rescue ArgumentError, NameError, TypeError, KeyError, FrozenError, IOError, SystemCallError => e
                raise e
              rescue StandardError => e
                handle_exception(e, level: :warn, operation: :dream_agenda_items)
                []
              else
                # A failure reading the optional extension may leave other
                # work available. Selection and inference failures must reach
                # the runner so the review remains pending.
                return [] unless result[:success]

                reviewed = reviewed_growth(result: result, data: data)
                recoveries = result.fetch(:recoveries, []).reject do |row|
                  Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.reviewed_recovery?(row: row, reviewed: reviewed)
                end
                items = result.fetch(:items).reject do |item|
                  receipts = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.growth_receipts(content: item.fetch(:content), recording: false)
                  receipts.any? { |key| reviewed.include?(key) }
                end
                items, recoveries = Legion::Extensions::Agentic::Imagination::Dream::Helpers::WorkflowForecast.select(
                  items: items, recoveries: recoveries, data: data, limit: limit, technical: technical
                ) do
                  Legion::Extensions::Agentic::Imagination.settings[:dream][:journal_enabled] &&
                    Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?
                end
                items, recoveries = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.admitted_growth(
                  data: data, items: items, recoveries: recoveries, queued: queued, technical: technical, limit: limit
                )
                record_recoveries!(data: data, recoveries: recoveries.first(limit))
                items.max_by(limit) { |item| [item.dig(:content, :evidence) ? 1 : 0, item.fetch(:weight)] }
              end

              def record_recoveries!(data:, recoveries:, **)
                return if recoveries.empty?

                data[:verified_outcomes] = recoveries.map { |row| row.fetch(:description) }
                recoveries.each do |row|
                  keys = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.recovery_receipts(row: row, recording: true)
                  data[:signatures]&.concat(keys)
                end
              end

              def reviewed_growth(result:, data:, **)
                reviewed = data[:reviewed_signatures] || Set.new
                return reviewed unless data[:history_scopes]

                receipts = result.fetch(:recoveries, []).each_with_object(Set.new) do |row, keys|
                  next if Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.reviewed_recovery?(row: row, reviewed: reviewed)

                  keys.merge(Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.recovery_receipts(row: row, recording: false))
                end
                result.fetch(:items).each do |item|
                  next unless item.dig(:content, :evidence)

                  keys = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.growth_receipts(content: item.fetch(:content), recording: false)
                  receipts.merge(keys) unless keys.any? { |key| reviewed.include?(key) }
                end
                unseen = receipts - reviewed
                return reviewed if unseen.empty?

                matching = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.reviewed(
                  scopes: data[:history_scopes], signatures: unseen, since: 0
                )
                reviewed.merge(matching.keys)
              end
            end
          end
        end
      end
    end
  end
end
