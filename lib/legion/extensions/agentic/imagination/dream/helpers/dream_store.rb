# frozen_string_literal: true

require 'concurrent/map'
require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/dream/helpers/constants'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            class DreamStore
              include Legion::Logging::Helper

              # Core, standalone clients and other runner hosts can share the
              # mixin without depending on any particular constructor.
              @active = Concurrent::Map.new

              class << self
                private

                attr_reader :active
              end

              def self.admit!(owner:, **)
                active.put_if_absent(owner.object_id, true).nil?
              end

              def self.release!(owner:, **)
                active.delete(owner.object_id)
              end

              attr_reader :agenda, :walk_results, :contradictions, :entropy_history

              def initialize(**)
                @agenda          = []
                @pending_traces  = {}.compare_by_identity
                @walk_results    = []
                @contradictions  = []
                @entropy_history = []
              end

              def add_agenda_item(type:, content:, weight:, **)
                types = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Constants::AGENDA_ITEM_TYPES
                raise ArgumentError, "unknown agenda item type: #{type.inspect}; must be one of #{types.inspect}" unless types.include?(type)

                clamped_weight = weight.clamp(0.0, 1.0)

                @agenda << {
                  type:       type,
                  content:    content,
                  weight:     clamped_weight,
                  created_at: Time.now.utc
                }

                trim_agenda!
              end

              # A particular agenda item owns its Memory UUID only until its
              # write is acknowledged. A later, identical proposal is new work.
              def stage_trace!(item:, trace:, **)
                existing = @pending_traces[item]
                raise ArgumentError, 'pending dream partition changed' if existing && existing[:partition_id] != trace[:partition_id]

                @agenda << item unless @agenda.any? { |queued| queued.equal?(item) }
                @pending_traces[item] ||= trace.slice(:trace_id, :partition_id)
                trace.merge(@pending_traces.fetch(item))
              end

              def pending_writes?(**) = !@pending_traces.empty?

              def retire_traces!(ids:, **)
                items = @pending_traces.filter_map { |item, trace| item if ids.include?(trace[:trace_id]) }
                acknowledge!(items: items)
              end

              def acknowledge!(items:, **)
                items.each { |item| @pending_traces.delete(item) }
                log.debug { "action=acknowledge_agenda entries=#{items.size} pending=#{@pending_traces.size}" }
                @agenda.delete_if { |item| items.any? { |written| written.equal?(item) } }
              end

              def record_walk_result(source_id:, path:, novelty_score:, **)
                @walk_results << {
                  source_id:     source_id,
                  path:          path,
                  novelty_score: novelty_score,
                  discovered_at: Time.now.utc
                }
              end

              def record_contradiction(trace_ids:, domain:, resolution:, **)
                @contradictions << {
                  trace_ids:   trace_ids,
                  domain:      domain,
                  resolution:  resolution,
                  resolved_at: Time.now.utc
                }
              end

              def record_entropy(entropy:, classification:, trend:, **)
                @entropy_history << {
                  entropy:        entropy,
                  classification: classification,
                  trend:          trend,
                  checked_at:     Time.now.utc
                }
              end

              def expire_stale!(**)
                cutoff = Time.now.utc - Legion::Extensions::Agentic::Imagination.settings[:dream][:partition_ttl]
                @agenda.reject!         { |item| item[:created_at] < cutoff }
                trim_agenda!
                @walk_results.reject!   { |item| item[:discovered_at] < cutoff }
                @contradictions.reject! { |item| item[:resolved_at] < cutoff }
                @entropy_history.reject! { |item| item[:checked_at] < cutoff }
              end

              def clear(**)
                @agenda.clear
                @pending_traces.clear
                @walk_results.clear
                @contradictions.clear
                @entropy_history.clear
              end

              private

              def trim_agenda!
                excess = @agenda.size - Legion::Extensions::Agentic::Imagination.settings[:dream][:agenda_max_items]
                if excess.positive?
                  @agenda.shift(excess)
                  log.debug { "action=trim_agenda evicted=#{excess} retained=#{@agenda.size}" }
                end
                @pending_traces.keep_if { |item, _| @agenda.any? { |queued| queued.equal?(item) } }
              end
            end
          end
        end
      end
    end
  end
end
