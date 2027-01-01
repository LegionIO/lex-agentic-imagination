# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module MemoryCommit
              include Legion::Logging::Helper

              def remember_pending_flush!(store:, data:, traces:, **)
                @pending_flush = {
                  store_id: store.object_id, session: session_identity, scope: data.fetch(:journal_scope),
                  ids: traces.map { |trace| trace.fetch(:trace_id) }, signatures: data.fetch(:signatures),
                  sources: data.fetch(:source_ids), windowed: data[:windowed], before_trace_id: data[:before_trace_id],
                  started: ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
                }
              end

              def session_identity
                # Standalone clients can run without the host session context.
                Legion::Context.current_session&.object_id if defined?(Legion::Context)
              end

              def retry_pending_flush(store:, **)
                receipt = @pending_flush
                unless pending_flush_current?(store: store, receipt: receipt)
                  log.warn { "action=retry_pending_flush status=skipped reason=stale_agenda traces=#{receipt[:ids].size}" }
                  discard_pending_flush!
                  return { success: false, status: :skipped, reason: :stale_agenda }
                end

                # Never reconstruct a forgotten trace or rerun inference on retry.
                if receipt[:windowed]
                  store.flush(source_ids: receipt[:sources], before_trace_id: receipt[:before_trace_id])
                else
                  store.flush
                end
                results = { consolidation_commit: { traces_written: receipt[:ids].size, dream_store_cleared: true, recovered: true } }
                data = { journal_scope: receipt[:scope], signatures: receipt[:signatures], journal_narrative: nil }
                checkpoint_journal!(results: results, phase_data: data, interrupted: false)
                log.info { "action=retry_pending_flush status=recovered traces=#{receipt[:ids].size}" }
                return shutdown_result(phases: results) if Legion::Settings[:client][:shutting_down]

                { success: true, status: :completed, phases: results }
              end

              def pending_flush_current?(store:, receipt:, **)
                return false unless receipt[:store_id] == store.object_id && receipt[:session] == session_identity

                age = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC) - receipt[:started]
                return false if age >= Legion::Extensions::Agentic::Imagination.settings[:dream][:partition_ttl]
                unless receipt[:scope] == Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.scope(partition: store.partition_id)
                  return false
                end

                receipt[:sources].each do |id|
                  trace = store.trace(trace_id: id)
                  return false unless trace && Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.public_input?(trace: trace)
                end

                receipt[:ids].all? do |id|
                  trace = store.trace(trace_id: id)
                  next false unless trace && trace[:partition_id] == store.partition_id && trace[:storage_tier].to_s != 'erased'

                  trace[:trace_type] == :semantic && trace[:content_payload].is_a?(Hash) && trace[:content_payload][:dream_agenda]
                end
              end

              def discard_pending_flush!
                return unless @pending_flush

                dream_store.retire_traces!(ids: @pending_flush[:ids])
                @pending_flush = nil
              end
            end
          end
        end
      end
    end
  end
end
