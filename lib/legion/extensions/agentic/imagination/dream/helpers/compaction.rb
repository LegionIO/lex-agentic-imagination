# frozen_string_literal: true

require 'digest/sha2'
require 'fileutils'
require 'tempfile'
require 'time'
require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/dream/helpers/dream_journal'
require 'legion/extensions/agentic/imagination/dream/helpers/evidence'
require 'legion/extensions/agentic/imagination/dream/helpers/llm_enhancer'
require 'legion/extensions/agentic/imagination/dream/helpers/retained_questions'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            # A summary file commits one batch. Its name records the final source
            # in chronological order. Failed replies and partial files never advance it.
            class Compaction
              include Legion::Logging::Helper

              def initialize(scope:, partition: nil, **)
                raise ArgumentError, 'invalid dream scope' unless scope.is_a?(String) && scope.match?(/\A[a-f0-9]{64}\z/)

                @scope = scope
                @scopes = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.history_scopes(scope: scope, partition: partition)
                @dream = Legion::Extensions::Agentic::Imagination.settings[:dream]
                @limits = @dream[:compaction]
                @directory = File.expand_path(@dream[:journal_directory])
                validate!
              end

              def recent(**)
                return [] unless enabled? && @limits[:context_limit].positive?

                limit = @limits[:context_limit]
                files(count: limit).lazy.flat_map do |name|
                  path = File.join(@directory, name)
                  File.open(path, File::RDONLY | File::NOFOLLOW) do |file|
                    file.each_line.lazy.filter_map do |line|
                      next unless line.start_with?('- ')

                      Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.compaction_summary(line: line.delete_prefix('- ').strip)
                    end.uniq.take(limit).to_a
                  end
                end.uniq.first(limit)
              rescue IOError, SystemCallError => e
                handle_exception(e, level: :warn, operation: :recent_dream_summaries)
                []
              end

              def run(traces:, store: nil, **)
                progress = { batches: 0, inputs: 0, summaries: 0 }
                unless enabled?
                  log.debug { 'action=compact_history status=disabled' }
                  return progress.merge(status: :disabled)
                end

                FileUtils.mkdir_p(@directory)
                File.open(File.join(@directory, ".compact-#{@scopes.min}.lock"), File::RDWR | File::CREAT | File::NOFOLLOW, 0o600) do |lock|
                  unless lock.flock(File::LOCK_EX | File::LOCK_NB)
                    log.debug { 'action=compact_history status=busy' }
                    return progress.merge(status: :busy)
                  end

                  @questions = Legion::Extensions::Agentic::Imagination::Dream::Helpers::RetainedQuestions.new(
                    directory: @directory, scopes: @scopes, limits: @limits
                  )
                  pending = sources(traces: traces, store: store) do |reason, key, digest|
                    retain!(progress: progress, reason: reason, key: key, digest: digest)
                  end
                  return progress.merge(status: :deferred, reason: :shutting_down) if Legion::Settings[:client][:shutting_down]
                  return progress.merge(status: :waiting) if pending.empty? && progress[:retained]
                  return progress.merge(status: :current) if pending.empty?

                  compact_batches!(pending: pending, progress: progress) do |batch|
                    current_questions?(batch: batch, traces: traces, store: store)
                  end
                end
              end

              private

              def compact_batches!(pending:, progress:)
                correction = false
                @limits[:max_batches_per_cycle].downto(1) do |remaining|
                  break if pending.empty?
                  return progress.merge(status: :deferred, reason: :shutting_down) if Legion::Settings[:client][:shutting_down]

                  batch = limited_batch(pending: pending, progress: progress)
                  return incomplete_batch(progress: progress, batch: batch, pending: pending) if batch.size < @limits[:min_batch_size]

                  rejection = nil
                  summaries = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.compact(
                    sources: batch.map(&:last), limits: @limits, correction: correction
                  ) { |reason| rejection = reason }
                  unless yield(batch)
                    log.warn { 'action=compact_history status=waiting reason=stale_question' }
                    return progress.merge(status: :waiting, reason: :stale_question)
                  end
                  unless summaries
                    return progress.merge(status: :deferred, reason: :shutting_down) if Legion::Settings[:client][:shutting_down]

                    # A correction uses a remaining batch slot. Never retry a
                    # partial reply or move the cursor past a rejected batch.
                    if rejection && !correction && remaining > 1 && @dream[:recover_rejected_reply] == true
                      log.warn { "action=compact_history status=recovering reason=#{rejection} batch_size=#{batch.size}" }
                      correction = true
                      next
                    end

                    log.warn { "action=compact_history status=deferred reason=#{rejection || :no_valid_summary} batch_size=#{batch.size}" }
                    return progress.merge(status: :deferred, reason: rejection).compact
                  end

                  correction = false
                  commit!(batch: batch, summaries: summaries)
                  pending.shift(batch.size)
                  progress[:batches] += 1
                  progress[:inputs] += batch.size
                  progress[:summaries] += summaries.size
                end
                progress.merge(status: :compacted)
              end

              def enabled?
                @dream[:journal_enabled] && @limits[:enabled]
              end

              def incomplete_batch(progress:, batch:, pending:)
                return progress.merge(status: :waiting) if batch.size == pending.size

                log.warn do
                  "action=compact_history status=prompt_too_small fitted=#{batch.size} pending=#{pending.size} " \
                    "source_bytes=#{@limits[:source_bytes]} prompt_bytes=#{@limits[:prompt_bytes]}"
                end
                progress.merge(status: :prompt_too_small)
              end

              def validate!
                return if @limits[:enabled] == false

                raise ArgumentError, 'dream.compaction.enabled must be boolean' unless @limits[:enabled] == true

                %i[batch_size min_batch_size max_batches_per_cycle max_summaries_per_batch source_bytes prompt_bytes
                   summary_bytes max_output_tokens].each do |field|
                  value = @limits[field]
                  next if value.nil? && %i[source_bytes prompt_bytes max_output_tokens].include?(field)

                  raise ArgumentError, "invalid dream.compaction.#{field}" unless value.is_a?(Integer) && value.positive?
                end
                raise ArgumentError, 'invalid dream.compaction.min_batch_size' if @limits[:min_batch_size] > @limits[:batch_size]

                maximum = @limits[:context_limit]
                raise ArgumentError, 'invalid dream.compaction.context_limit' unless maximum.is_a?(Integer) && maximum >= 0
              end

              def files(count:, scopes: @scopes)
                return [] unless File.directory?(@directory)

                pattern = /\Acompact-#{Regexp.union(scopes)}-\d{8}_\d{6}_\d{6}-[a-f0-9]{64}(?:-q\d+)?\.md\z/
                entries = Dir.each_child(@directory).lazy.grep(pattern).select { |name| File.lstat(File.join(@directory, name)).file? }
                entries.max_by(count) do |name|
                  cursor, _, serial = name.split('-', 3).last.partition('-q')
                  [cursor.delete_suffix('.md'), serial.to_i]
                end
              end

              def checkpoint(scopes:)
                latest = files(count: 1, scopes: scopes).first
                latest.split('-', 3).last.partition('-q').first.delete_suffix('.md') if latest
              end

              def sources(traces:, store:, &)
                cursor = checkpoint(scopes: [@scope])
                @frontier = cursor
                @restored_ids = {}
                capacity = @limits[:batch_size] * @limits[:max_batches_per_cycle]
                pending = pending_agenda(traces: traces, store: store, cursor: cursor, capacity: capacity, &)
                journals = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.pending(
                  scope: @scope, cursor: cursor, limit: capacity
                ).map { |key, text| [key, nil, text] }
                log.debug { "action=select_compaction_sources agenda=#{pending.size} journals=#{journals.size} capacity=#{capacity} resumed=#{!cursor.nil?}" }
                selected = candidate_window(rows: pending + journals, capacity: capacity, &)
                log.debug { "action=compact_history pending=#{selected.size} batch_size=#{@limits[:batch_size]} min_batch=#{@limits[:min_batch_size]}" }
                selected
              end

              # A review window can start anywhere in the backlog. Always
              # compact from the saved cursor and include every tie at the
              # final microsecond before applying the digest tie-breaker.
              def pending_agenda(traces:, store:, cursor:, capacity:, &)
                # Both verified modes see the same unscoped legacy notes. A
                # cursor from the other mode cannot retire this mode's own work.
                @windowed = false
                legacy = @scopes.one? ? cursor : checkpoint(scopes: @scopes)
                if store.respond_to?(:dream_agenda_traces) # Memory 0.2.8 or later
                  groups = cursor == legacy ? [[cursor, [@scope, nil]]] : [[cursor, [@scope]], [legacy, [nil]]]
                  pages = groups.flat_map do |position, scopes|
                    frontier = position&.partition('-')&.first
                    since = frontier && utc_time(stamp: frontier)
                    rows = store.dream_agenda_traces(since: since, scopes: scopes)
                    break unless rows

                    earlier = @questions.earlier_times(frontier: frontier) if frontier
                    rows = question_rows(store: store, stamps: earlier, scopes: scopes).chain(rows) if earlier&.any?
                    ordered_agenda(rows: rows, cursor: position, capacity: capacity, &)
                  end
                  if pages
                    @windowed = true
                    return candidate_window(rows: pages, capacity: capacity, &)
                  end
                end
                candidates = traces.lazy.filter_map { |trace| source(trace: trace, cursor: cursor, legacy: legacy, &) }
                candidate_window(rows: candidates, capacity: capacity, &)
              end

              def utc_time(stamp:)
                Time.strptime("#{stamp} +0000", '%Y%m%d_%H%M%S_%N %z').utc
              end

              # Read only receipt timestamps. Rewinding the whole stream would
              # scan every intervening page again if one old trace was erased.
              def question_rows(store:, stamps:, scopes:)
                stamps.lazy.flat_map do |stamp|
                  rows = store.dream_agenda_traces(since: utc_time(stamp: stamp), scopes: scopes)
                  rows.lazy.take_while { |trace| trace[:created_at].to_time.getutc.strftime('%Y%m%d_%H%M%S_%6N') == stamp }
                end
              end

              def ordered_agenda(rows:, cursor:, capacity:, &)
                candidates = rows.lazy.filter_map { |trace| source(trace: trace, cursor: cursor, &) }
                ordered = candidates.chunk { |key, _| key.partition('-').first }.flat_map { |_, group| group.sort_by!(&:first) }
                candidate_window(rows: ordered, capacity: capacity, ordered: true, &)
              end

              # When the oldest questions cannot form a minimum batch,
              # refill their slots before stopping at the per-cycle limit.
              def candidate_window(rows:, capacity:, ordered: false, &)
                return rows.first(capacity) if ordered && !@limits[:prompt_bytes]
                return rows.min_by(capacity, &:first) unless @limits[:prompt_bytes]

                pending = []
                records = ordered ? rows : rows.sort_by(&:first)
                records.each do |row|
                  fit_minimum!(pending: pending, &) if pending.size == capacity
                  break if pending.size == capacity

                  pending << row
                end
                pending
              end

              def source(trace:, cursor:, legacy: cursor, &)
                payload = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.agenda_content(trace: trace, scope: @scope, legacy: true)
                return unless payload
                return unless trace[:created_at].is_a?(Time) || trace[:created_at].is_a?(DateTime)
                return if trace[:trace_id].to_s.empty?

                time = trace[:created_at].to_time.getutc.strftime('%Y%m%d_%H%M%S_%6N')
                key = "#{time}-#{Digest::SHA256.hexdigest(trace[:trace_id].to_s)}"
                marker = payload.key?(:dream_scope) ? cursor : legacy
                resumed = marker && key <= marker
                digest = @questions.reference(key: key, payload: payload)
                return if resumed && !@questions.eligible?(key: key, digest: digest)

                @restored_ids[key] = trace[:trace_id] if resumed
                agenda_note(payload: payload, key: key, digest: digest, resumed: resumed, &)
              end

              # A fresh read after inference prevents a changed or removed
              # question from being credited to an earlier retained receipt.
              def current_questions?(batch:, traces:, store:)
                remaining = @questions.restored(batch: batch)
                return true if remaining.empty?

                if @windowed
                  stamps = remaining.map { |key| key.partition('-').first }.uniq
                  rows = question_rows(store: store, stamps: stamps, scopes: [@scope, nil])
                elsif store.respond_to?(:trace)
                  rows = remaining.filter_map { |key| store.trace(trace_id: @restored_ids.fetch(key)) }
                end
                (rows || traces).each do |trace|
                  current = source(trace: trace, cursor: nil) { next }
                  next unless current && current[1] && @questions.eligible?(key: current.first, digest: current[2])

                  remaining.delete(current.first)
                  return true if remaining.empty?
                end
                false
              end

              # Keep one cursor per proposal. A question can survive without
              # its context, but a clipped question could reverse the check.
              def agenda_note(payload:, key:, digest:, resumed:)
                question = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.historical_excerpt(
                  text: payload[:question], limit: nil
                )
                description = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.historical_excerpt(
                  text: payload[:description], limit: @limits[:source_bytes]
                )
                return [key, nil, description] if question.empty? && !resumed && !description.empty?
                return if question.empty?

                if @limits[:source_bytes] && question.bytesize > @limits[:source_bytes]
                  yield :question_source_bytes, key, digest
                  return
                end
                if @limits[:prompt_bytes] && prompt_size(sources: [question]) > @limits[:prompt_bytes]
                  yield :question_prompt_bytes, key, digest
                  return
                end

                note = [question, description].reject(&:empty?).uniq.join("\n")
                note = question if @limits[:source_bytes] && note.bytesize > @limits[:source_bytes]
                [key, question, digest, note]
              end

              def retain!(progress:, reason:, key:, digest:)
                @questions.hold(key: key, digest: digest, reason: reason)
                counts = progress[:retained] ||= Hash.new(0)
                counts[reason] += 1
                return unless counts[reason] == 1

                log.warn do
                  "action=compact_history status=retained reason=#{reason} source_bytes=#{@limits[:source_bytes]} prompt_bytes=#{@limits[:prompt_bytes]}"
                end
              end

              def prompt_size(sources:)
                Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.compaction_prompt(sources: sources, limits: @limits).bytesize
              end

              def limited_batch(pending:, progress:)
                return pending.first(@limits[:batch_size]) unless @limits[:prompt_bytes]

                fit_minimum!(pending: pending) do |reason, key, digest|
                  retain!(progress: progress, reason: reason, key: key, digest: digest)
                end
                candidates = pending.first(@limits[:batch_size])
                batch = []
                candidates.each do |row|
                  break if prompt_size(sources: batch.map(&:last) + [row.last]) > @limits[:prompt_bytes]

                  batch << row
                end
                batch
              end

              # Keep the full check ahead of its description. If even that
              # prevents a batch, retain it in Memory and try the next notes.
              def fit_minimum!(pending:)
                count = @limits[:min_batch_size]
                pending.size.times do
                  group = pending.first(count)
                  break if group.size < count || prompt_size(sources: group.map(&:last)) <= @limits[:prompt_bytes]

                  if prompt_size(sources: group.map { |_, question, text| question || text }) <= @limits[:prompt_bytes]
                    group.each { |row| row[-1] = row[1] if row[1] }
                    break
                  end
                  questions = group.select { |_, question, _| question }
                  break if questions.empty?

                  largest = questions.max_by { |_, question, _| prompt_size(sources: [question]) }

                  yield :question_prompt_bytes, largest.first, largest[2]
                  pending.delete(largest)
                end
              end

              def commit!(batch:, summaries:)
                # A retry can consist entirely of older records. Keep the
                # forward cursor and publish a new file alongside its predecessor.
                cursor = [@frontier, batch.last.first].compact.max
                suffix, records = @questions.changes(batch: batch)
                path = File.join(@directory, "compact-#{@scope}-#{cursor}#{suffix}.md")
                Tempfile.create('summary', @directory) do |file|
                  file.puts '# Dream compaction', *records, '', "Derived from #{batch.size} previous dream notes.", ''
                  summaries.each { |line| file.puts "- #{line}" }
                  file.close
                  File.rename(file.path, path)
                end
                @frontier = cursor
                log.info { "action=compact_batch status=committed inputs=#{batch.size} summaries=#{summaries.size}" }
              end
            end
          end
        end
      end
    end
  end
end
