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

                  pending = sources(traces: traces, store: store) { |reason| retain!(progress: progress, reason: reason) }
                  return progress.merge(status: :deferred, reason: :shutting_down) if Legion::Settings[:client][:shutting_down]
                  return progress.merge(status: :waiting) if pending.empty? && progress[:retained]
                  return progress.merge(status: :current) if pending.empty?

                  compact_batches!(pending: pending, progress: progress)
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
                  commit!(cursor: batch.last.first, count: batch.size, summaries: summaries)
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

                pattern = /\Acompact-#{Regexp.union(scopes)}-\d{8}_\d{6}_\d{6}-[a-f0-9]{64}\.md\z/
                entries = Dir.each_child(@directory).lazy.grep(pattern).select { |name| File.lstat(File.join(@directory, name)).file? }
                entries.max_by(count) { |name| name.split('-', 3).last }
              end

              def checkpoint(scopes:)
                latest = files(count: 1, scopes: scopes).first
                latest.split('-', 3).last.delete_suffix('.md') if latest
              end

              def sources(traces:, store:, &)
                cursor = checkpoint(scopes: [@scope])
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
                legacy = @scopes.one? ? cursor : checkpoint(scopes: @scopes)
                if store.respond_to?(:dream_agenda_traces) # Memory 0.2.8 or later
                  groups = cursor == legacy ? [[cursor, [@scope, nil]]] : [[cursor, [@scope]], [legacy, [nil]]]
                  pages = groups.flat_map do |position, scopes|
                    since = position && Time.strptime("#{position.partition('-').first} +0000", '%Y%m%d_%H%M%S_%N %z').utc
                    rows = store.dream_agenda_traces(since: since, scopes: scopes)
                    break unless rows

                    ordered_agenda(rows: rows, cursor: position, capacity: capacity, &)
                  end
                  return candidate_window(rows: pages, capacity: capacity, &) if pages
                end
                candidates = traces.lazy.filter_map { |trace| source(trace: trace, cursor: cursor, legacy: legacy, &) }
                candidate_window(rows: candidates, capacity: capacity, &)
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
                return if marker && key <= marker

                agenda_note(payload: payload, key: key, &)
              end

              # Keep one cursor per proposal. A question can survive without
              # its context, but a clipped question could reverse the check.
              def agenda_note(payload:, key:)
                question = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.historical_excerpt(
                  text: payload[:question], limit: nil
                )
                description = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.historical_excerpt(
                  text: payload[:description], limit: @limits[:source_bytes]
                )
                return [key, nil, description] if question.empty? && !description.empty?
                return if question.empty?

                if @limits[:source_bytes] && question.bytesize > @limits[:source_bytes]
                  yield :question_source_bytes
                  return
                end
                if @limits[:prompt_bytes] && prompt_size(sources: [question]) > @limits[:prompt_bytes]
                  yield :question_prompt_bytes
                  return
                end

                note = [question, description].reject(&:empty?).uniq.join("\n")
                note = question if @limits[:source_bytes] && note.bytesize > @limits[:source_bytes]
                [key, question, note]
              end

              def retain!(progress:, reason:)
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

                fit_minimum!(pending: pending) { |reason| retain!(progress: progress, reason: reason) }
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

                  yield :question_prompt_bytes
                  pending.delete(largest)
                end
              end

              def commit!(cursor:, count:, summaries:)
                path = File.join(@directory, "compact-#{@scope}-#{cursor}.md")
                Tempfile.create('summary', @directory) do |file|
                  file.puts '# Dream compaction', '', "Derived from #{count} previous dream notes.", ''
                  summaries.each { |line| file.puts "- #{line}" }
                  file.close
                  File.rename(file.path, path)
                end
                log.info { "action=compact_batch status=committed inputs=#{count} summaries=#{summaries.size}" }
              end
            end
          end
        end
      end
    end
  end
end
