# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module JournalPreparation
              include Legion::Logging::Helper

              def narrate_prepared(data:, narrative:, **)
                # Language 0.1.18 can record an already completed reply without
                # calling the model. Older hosts still use this cycle's journal.
                client = Legion::Extensions::Agentic::Language::Narrator::Client.new if defined?(Legion::Extensions::Agentic::Language::Narrator::Client)
                unless client && client.method(:narrate).parameters.include?(%i[key prepared_narrative])
                  return { success: true, source: :llm, mood: :reflective, narrative: narrative }
                end

                evidence = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.review(data: data)
                context = { tick_results: data.slice(:dream_reflection), cognitive_state: { source: :dream, evidence: evidence },
                            prior_narrations: Array(data[:previous_narrations]) }
                entry = client.narrate(**context, prepared_narrative: narrative)
                # A technical comparison cannot fall back to an unrestricted
                # rewrite of the measurements when screening declines it.
                return entry if data[:workflow_reviews]
                return entry unless entry[:status] == :deferred && entry[:reason] == :unusable_narration
                return entry unless Legion::Extensions::Agentic::Imagination.settings[:dream][:recover_rejected_reply] == true
                return entry unless Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?

                # Omitting prepared_narrative asks Language to generate from its
                # screened projection. The rejected reply never enters the prompt.
                log.warn { 'action=prepare_journal status=recovering reason=unusable_narration source=language' }
                replacement = client.narrate(**context)
                replacement[:source] == :mechanical ? entry : replacement
              end

              def prepare_journal(results:, data:, dreams:, **)
                return { status: :deferred } if results[:agenda_formation][:status] == :deferred
                return { status: :skipped } if data[:empty_review]
                return { status: :skipped } unless Legion::Extensions::Agentic::Imagination.settings[:dream][:journal_enabled]

                supplied = data.key?(:combined_narrative)
                narrative = data.delete(:combined_narrative)
                preview = data.merge(agenda_snapshot: dreams.agenda.dup)
                if supplied
                  return { status: :deferred, reason: :empty_journal } unless narrative.is_a?(String) && narrative.valid_encoding? && !narrative.strip.empty?

                  log.info { "action=prepare_journal status=prepared source=agenda response_bytes=#{narrative.bytesize}" }
                else
                  return { status: :skipped } unless Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?

                  narrative = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.narrate_journal(
                    results: results, phase_data: preview
                  ) do |question|
                    data[:workflow_check] = question
                    preview[:workflow_check] = question
                  end
                end
                return { status: :deferred, reason: data[:workflow_reviews] ? :invalid_forecast_choice : :empty_journal } unless narrative

                # Screen before committing. A repeated entry advances evidence
                # without retaining duplicate text. Any other rejection can retry.
                entry = narrate_prepared(data: preview, narrative: narrative)
                data[:prepared_narration] = entry
                return { status: :ready, narrative: entry.fetch(:narrative) } if entry[:success]
                return { status: :skipped } if entry[:reason] == :repeated_dream

                { status: :deferred, reason: entry[:reason] }
              end

              def checkpoint_journal!(results:, phase_data:, interrupted:, **)
                return if phase_data[:empty_review]

                Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.write_entry(results: results, phase_data: phase_data)
                discard_pending_flush!
              rescue IOError, SystemCallError => e
                raise unless interrupted

                # A filesystem error must not replace the phase failure being unwound.
                handle_exception(e, level: :error, operation: :write_dream_journal)
              end
            end
          end
        end
      end
    end
  end
end
