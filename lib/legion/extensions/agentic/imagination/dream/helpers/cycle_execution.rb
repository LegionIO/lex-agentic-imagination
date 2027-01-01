# frozen_string_literal: true

require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module CycleExecution
              include Legion::Logging::Helper

              def run_cycle(data:, tracked:, **)
                return shutdown_result(phases: {}) if Legion::Settings[:client][:shutting_down]

                admitted = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamStore.admit!(owner: self)
                unless admitted
                  log.debug { 'action=execute_dream_cycle status=deferred reason=cycle_active' }
                  return { success: false, status: :deferred, reason: :cycle_active }
                end

                started = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC, :millisecond)

                client = memory
                store = memory_window(client: client)
                return unavailable_memory(client: client, tracked: tracked) unless store

                if store.is_a?(Legion::Extensions::Agentic::Memory::Trace::Helpers::Store) && store.identity
                  discard_pending_flush!
                  log.debug { 'action=execute_dream_cycle status=skipped reason=personal_store' }
                  return { success: false, status: :skipped, reason: :personal_store }
                end
                if @pending_flush
                  log.info { "action=retry_pending_flush traces=#{@pending_flush[:ids].size}" }
                  return retry_pending_flush(store: store)
                end

                # A cache store may have been populated by another runner.
                store.reload if store.is_a?(Legion::Extensions::Agentic::Memory::Trace::Helpers::CacheStore)
                prior = dream_store
                prior.expire_stale!
                draft = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamStore.new
                draft.agenda.concat(prior.agenda)
                run_phases(store: store, data: data, dreams: draft, pending: prior)
              rescue StandardError => e
                # Memory 0.2.8 reports an erased or superseded source separately
                # from ordinary storage failures. Only that window is retired.
                unless defined?(Legion::Extensions::Agentic::Memory::Trace::Helpers::LocalPersistence::StaleWindow) &&
                       e.is_a?(Legion::Extensions::Agentic::Memory::Trace::Helpers::LocalPersistence::StaleWindow)
                  raise
                end

                discard_pending_flush!
                raise unless tracked

                handle_exception(e, level: :warn, operation: :dream_window)
                { success: false, status: :skipped, reason: :stale_window }
              ensure
                Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamStore.release!(owner: self) if admitted
                log.debug { "action=execute_dream_cycle elapsed_ms=#{::Process.clock_gettime(::Process::CLOCK_MONOTONIC, :millisecond) - started}" } if started
              end

              def run_phases(store:, data:, dreams:, pending:, **)
                results = {}
                committed = false
                interrupted = true
                log.info('[dream] cycle starting')
                begin
                  Legion::Extensions::Agentic::Imagination::Dream::Helpers::Constants::DREAM_CYCLE_PHASES.each do |phase|
                    break if Legion::Settings[:client][:shutting_down]

                    started = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC, :millisecond)
                    log.debug { "action=dream_phase phase=#{phase} status=started" }
                    results[phase] = public_send(:"phase_#{phase}", store: store, data: data, dreams: dreams, pending: pending)
                    if results[phase].key?(:error)
                      log.warn { "action=dream_phase phase=#{phase} status=failed" }
                      return { success: false, status: :failed, phase: phase, phases: results }
                    end

                    committed = true if phase == :consolidation_commit
                    log.debug do
                      "action=dream_phase phase=#{phase} status=#{results[phase].fetch(:status, :completed)} " \
                        "elapsed_ms=#{::Process.clock_gettime(::Process::CLOCK_MONOTONIC, :millisecond) - started}"
                    end
                    break if Legion::Settings[:client][:shutting_down]

                    if phase == :memory_audit && select_review!(data: data, dreams: dreams) == :compact
                      store.flush
                      return compact_history(store: store, results: results, scope: data[:journal_scope])
                    end
                    next unless phase == :agenda_formation

                    reflection = prepare_journal(results: results, data: data, dreams: dreams)
                    data[:journal_narrative] = reflection[:narrative]
                    break if Legion::Settings[:client][:shutting_down]
                    next unless reflection[:status] == :deferred

                    log.warn { "action=prepare_journal status=deferred reason=#{reflection.fetch(:reason, :agenda_deferred)}" }
                    store.flush unless data[:windowed]
                    return reflection.merge(success: false, phases: results)
                  end
                  interrupted = false
                ensure
                  # Once Memory has accepted the batch, record its signatures even if
                  # shutdown or a later phase interrupts us. Explicit nil skips inference.
                  checkpoint_journal!(results: results, phase_data: data, interrupted: interrupted) if committed
                end
                return shutdown_result(phases: results, store: store, windowed: data[:windowed]) if Legion::Settings[:client][:shutting_down]

                log.info("[dream] cycle complete: #{results.keys.join(', ')}")
                { success: true, status: :completed, phases: results }
              end

              def tracked?(task_id:, **)
                return false unless task_id && defined?(Legion::Context.current_task_context)
                return false unless equal?(Legion::Extensions::Agentic::Imagination::Dream::Runners::DreamCycle)

                task = Legion::Context.current_task_context
                task && task[:task_id] == task_id && task[:runner_class] == name && task[:function].to_s == 'execute_dream_cycle'
              end

              def skipped_reason(result:, data:, **)
                return result[:reason] if result[:status] == :skipped || result[:reason] == :cycle_active
                return :no_current_observations if result[:status] == :completed && data[:empty_review] && !data[:entropy]
                return unless %i[disabled current waiting busy].include?(result[:status])

                # A full batch may have committed before a smaller remainder
                # had to wait. That work is genuine even when the tail is idle.
                result[:status] if result.dig(:phases, :compaction, :batches).zero?
              end

              def unavailable_memory(client:, tracked:, **)
                stale = tracked && @pending_flush
                discard_pending_flush!
                return { success: false, status: :skipped, reason: :stale_agenda } if stale

                # Memory is optional. An installed client that cannot open a
                # fresh store is a failure, unlike a declined retry.
                log.warn('[dream] skipping cycle: lex-agentic-memory store unavailable')
                { success: false, status: tracked && client ? :failed : :skipped, reason: :memory_not_available }
              end

              def shutdown_result(phases:, store: nil, windowed: false, **)
                # An interrupted window stays eligible on the next boot.
                store&.flush unless windowed || phases.key?(:consolidation_commit)
                log.info("[dream] deferred for shutdown after #{phases.size} phases")
                { success: false, status: :deferred, reason: :shutting_down, phases: phases }
              end
            end
          end
        end
      end
    end
  end
end
