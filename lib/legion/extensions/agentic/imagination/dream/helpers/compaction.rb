# frozen_string_literal: true

require 'digest/sha2'
require 'fileutils'
require 'securerandom'
require 'tempfile'
require 'time'
require 'legion/json/helper'
require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/dream/helpers/dream_journal'
require 'legion/extensions/agentic/imagination/dream/helpers/dream_store'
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
              include Legion::JSON::Helper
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

                admitted = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamStore.admit!(owner: self)
                return progress.merge(status: :busy, reason: :cycle_active) unless admitted

                FileUtils.mkdir_p(@directory)
                File.open(File.join(@directory, ".compact-#{@scopes.min}.lock"), File::RDWR | File::CREAT | File::NOFOLLOW, 0o600) do |file|
                  @receipt_file = file
                  receipt = pending_receipt
                  if receipt.is_a?(Symbol)
                    return progress.merge(status: receipt == :receipt_changed ? :waiting : :busy, reason: receipt)
                  end

                  completed = receipt[:state] == 'complete'
                  pending, source_limits = pending_sources(receipt: receipt, traces: traces, store: store, progress: progress)
                  if pending.is_a?(Symbol)
                    return progress.merge(status: pending == :receipt_changed ? :busy : :waiting, reason: pending)
                  end
                  return progress.merge(status: :deferred, reason: :shutting_down) if Legion::Settings[:client][:shutting_down]

                  if pending.empty? && receipt[:state] == 'complete'
                    retire_receipt!(receipt: receipt)
                    return progress.merge(status: :waiting, reason: :stale_source)
                  end
                  return progress.merge(status: :waiting) if pending.empty? && progress[:retained]
                  return progress.merge(status: :current) if pending.empty?

                  compact_batches!(pending: pending, progress: progress, completed: completed) do |batch|
                    current_sources?(batch: batch, traces: traces, store: store, limits: source_limits)
                  end
                ensure
                  @receipt_file = nil
                end
              ensure
                Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamStore.release!(owner: self) if admitted
              end

              def pending_sources(receipt:, traces:, store:, progress:, **)
                limits = receipt[:state] == 'complete' ? receipt.fetch(:limits, @limits) : @limits
                @questions = Legion::Extensions::Agentic::Imagination::Dream::Helpers::RetainedQuestions.new(
                  directory: @directory, scopes: @scopes, limits: limits
                )
                unless receipt[:state] == 'complete'
                  pending = sources(traces: traces, store: store) do |reason, key, digest|
                    retain!(progress: progress, reason: reason, key: key, digest: digest)
                  end
                  return [pending, limits]
                end

                @frontier = checkpoint(scopes: [@scope])
                return [:receipt_changed, limits] unless receipt[:cursor] == @frontier

                pending = receipt_sources(receipt: receipt, traces: traces, store: store, limits: limits)
                return [pending, limits] if receipt.key?(:limits) || batch_claim(batch: pending) == receipt[:sources]

                legacy_receipt_sources(receipt: receipt, traces: traces, store: store)
              end

              def compact_batches!(pending:, progress:, completed: false, **)
                correction = nil
                @limits[:max_batches_per_cycle].downto(1) do |remaining|
                  break if pending.empty?
                  return progress.merge(status: :deferred, reason: :shutting_down) if Legion::Settings[:client][:shutting_down]

                  if completed
                    batch = pending.dup
                  else
                    batch = limited_batch(pending: pending, progress: progress)
                    batch = ordered_prefix(batch: batch, available: pending.size, correction: correction)
                    return incomplete_batch(progress: progress, batch: batch, pending: pending) if batch.size < @limits[:min_batch_size]
                  end

                  signature = Digest::SHA256.hexdigest(json_dump(batch.map(&:first)))
                  log.debug { "action=compact_history status=selected inputs=#{batch.size} signature=#{signature} correction=#{!correction.nil?}" }
                  receipt = claim_batch!(batch: batch, correction: !correction.nil?)
                  if receipt.is_a?(Symbol)
                    return progress.merge(status: receipt == :stale_source ? :waiting : :busy, reason: receipt)
                  end
                  return progress.merge(status: :deferred) unless receipt

                  summaries, rejection = batch_response!(receipt: receipt, batch: batch, correction: !correction.nil?)
                  unless yield(batch)
                    retire_receipt!(receipt: receipt) if summaries
                    reason = @questions.restored(batch: batch).empty? ? :stale_source : :stale_question
                    log.warn { "action=compact_history status=waiting reason=#{reason} signature=#{signature}" }
                    return progress.merge(status: :waiting, reason: reason)
                  end
                  unless summaries
                    result = rejected_batch_result(progress: progress, rejection: rejection, correction: correction,
                                                   remaining: remaining, batch_size: batch.size)
                    return result unless result == :correct

                    correction = rejection
                    next
                  end

                  correction = nil
                  committed = commit!(batch: batch, summaries: summaries, receipt: receipt)
                  return progress.merge(status: :busy, reason: :receipt_changed) unless committed == true

                  log.info { "action=compact_batch status=committed inputs=#{batch.size} summaries=#{summaries.size} signature=#{signature}" }
                  pending.shift(batch.size)
                  progress[:batches] += 1
                  progress[:inputs] += batch.size
                  progress[:summaries] += summaries.size
                end
                progress.merge(status: :compacted)
              end

              def rejected_batch_result(progress:, rejection:, correction:, remaining:, batch_size:, **)
                return progress.merge(status: :deferred, reason: :shutting_down) if Legion::Settings[:client][:shutting_down]

                # A correction consumes a remaining batch slot. An incomplete
                # or uncertain reply never starts another call in this cycle.
                if rejection && !correction && remaining > 1 && @dream[:recover_rejected_reply] == true
                  log.warn { "action=compact_history status=recovering reason=#{rejection} batch_size=#{batch_size}" }
                  return :correct
                end

                log.warn { "action=compact_history status=deferred reason=#{rejection || :no_valid_summary} batch_size=#{batch_size}" }
                progress.merge(status: :deferred, reason: rejection).compact
              end

              def pending_receipt
                receipt = receipt_snapshot
                return :receipt_busy if receipt == :busy
                return :unknown_dispatch if receipt[:state] == 'dispatching'

                if receipt[:state] == 'complete' && committed_receipt?(receipt: receipt)
                  retire_receipt!(receipt: receipt)
                  receipt = receipt_snapshot
                  return :receipt_busy if receipt == :busy
                end
                @receipt_generation = receipt.fetch(:generation)
                return :receipt_changed if receipt[:state] == 'complete' && receipt[:scope] != @scope

                receipt
              end

              def batch_response!(receipt:, batch:, correction:, **)
                return [receipt[:summaries], nil] if receipt[:summaries]

                rejection = nil
                received = false
                cleared = false
                disposition = lambda do |submitted:, response: nil|
                  if submitted
                    received = terminal_response?(response: response)
                  else
                    retire_receipt!(receipt: receipt)
                    cleared = true
                  end
                end
                summaries = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.compact(
                  sources: batch.map(&:last), limits: @limits, correction: correction, on_disposition: disposition
                ) { |reason| rejection = reason }
                if summaries
                  update_receipt!(receipt: receipt, changes: { state: 'complete', summaries: summaries })
                elsif (received || rejection) && !cleared
                  retire_receipt!(receipt: receipt)
                end
                [summaries, rejection]
              end

              def terminal_response?(response:, **)
                response.is_a?(Legion::LLM::Inference::Response) && response.stop.is_a?(Hash) &&
                  %i[end_turn stop_sequence max_tokens content_filter tool_use].include?(response.stop[:reason])
              end

              # The existing scope lock protects only receipt updates. Inference and
              # live-source reads run unlocked. An uncertain submission stays visible
              # here across restart and never becomes permission to submit it again.
              def with_receipt_lock(wait: false, **)
                operation = wait ? File::LOCK_EX : File::LOCK_EX | File::LOCK_NB
                return :busy unless @receipt_file.flock(operation)

                begin
                  @receipt_file.rewind
                  text = @receipt_file.read
                  receipt = text.empty? ? { state: 'idle', generation: 0 } : json_load(text)
                  unless receipt.is_a?(Hash) && %w[idle dispatching complete].include?(receipt[:state]) &&
                         receipt[:generation].is_a?(Integer) && receipt[:generation] >= 0
                    raise ArgumentError, 'invalid dream compaction receipt'
                  end

                  yield receipt
                ensure
                  @receipt_file.flock(File::LOCK_UN)
                end
              end

              def receipt_snapshot
                with_receipt_lock { |receipt| receipt }
              end

              def save_receipt!(receipt:, **)
                @receipt_file.rewind
                @receipt_file.write(json_dump(receipt))
                @receipt_file.truncate(@receipt_file.pos)
                @receipt_file.flush
                @receipt_file.fsync
                @receipt_generation = receipt.fetch(:generation)
                receipt
              end

              def update_receipt!(receipt:, changes:, **)
                result = with_receipt_lock(wait: true) do |current|
                  raise IOError, 'dream compaction receipt changed' unless current[:attempt] == receipt[:attempt]

                  save_receipt!(receipt: current.merge(changes).merge(generation: current.fetch(:generation) + 1))
                end
                raise IOError, 'dream compaction receipt busy' if result == :busy

                result
              end

              def retire_receipt!(receipt:, **)
                result = with_receipt_lock(wait: true) do |current|
                  raise IOError, 'dream compaction receipt changed' unless current[:attempt] == receipt[:attempt]

                  save_receipt!(receipt: { state: 'idle', generation: current.fetch(:generation) + 1 })
                end
                raise IOError, 'dream compaction receipt busy' if result == :busy

                result
              end

              def committed_receipt?(receipt:, **)
                output = receipt[:output]
                return false unless output.is_a?(String) && File.basename(output) == output

                path = File.join(@directory, output)
                return false unless File.file?(path)

                File.open(path, File::RDONLY | File::NOFOLLOW) do |file|
                  file.gets == "# Dream compaction\n" && file.gets == "<!-- Compaction attempt: #{receipt.fetch(:attempt)} -->\n"
                end
              end

              def reusable_summaries?(summaries:, **)
                summaries.is_a?(Array) && summaries.size.between?(1, @limits[:max_summaries_per_batch]) && summaries.all? do |line|
                  line.is_a?(String) && line.bytesize <= @limits[:summary_bytes] &&
                    Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.compaction_summary(line: line) == line
                end
              end

              def policy_digest
                Digest::SHA256.hexdigest(json_dump(@limits))
              end

              def claim_batch!(batch:, correction:, **)
                input = batch_claim(batch: batch)
                digest = Digest::SHA256.hexdigest(json_dump([@scope, @scopes.sort, @frontier, @limits, input]))
                available = Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?
                snapshot = receipt_snapshot
                return :receipt_busy if snapshot == :busy

                reusable = snapshot[:state] == 'complete' && reusable_summaries?(summaries: snapshot[:summaries])
                with_receipt_lock do |current|
                  next :receipt_changed unless current.fetch(:generation) == @receipt_generation
                  next current if reusable && current[:attempt] == snapshot[:attempt] && current[:scope] == @scope &&
                                  current[:cursor] == @frontier && current[:sources] == input
                  next :unknown_dispatch if current[:state] == 'dispatching'

                  if current[:state] == 'complete'
                    next :receipt_changed unless current[:scope] == @scope && current[:cursor] == @frontier

                    # A known completed answer may be discarded after its exact
                    # input changes. A pending submission is never retired here.
                    save_receipt!(receipt: { state: 'idle', generation: current.fetch(:generation) + 1 })
                    next :stale_source
                  end
                  next unless available

                  save_receipt!(receipt: {
                                  state: 'dispatching', generation: current.fetch(:generation) + 1,
                    attempt: SecureRandom.uuid, scope: @scope, scopes: @scopes, cursor: @frontier,
                    input_digest: digest, policy_digest: policy_digest, sources: input, limits: @limits, correction: correction
                                })
                end
              end

              def batch_claim(batch:, **)
                batch.map { |key, _, digest, reference, text| [key, digest, reference, Digest::SHA256.hexdigest(text)] }
              end

              # Earlier receipts did not record their input limits. Accept an
              # exact unlimited projection, otherwise preserve a current claim
              # until its original configured projection can be checked.
              def legacy_receipt_sources(receipt:, traces:, store:, **)
                limits = @limits.merge(source_bytes: nil, prompt_bytes: nil)
                @questions = Legion::Extensions::Agentic::Imagination::Dream::Helpers::RetainedQuestions.new(
                  directory: @directory, scopes: @scopes, limits: limits
                )
                batch = receipt_sources(receipt: receipt, traces: traces, store: store, limits: limits)
                return [batch, limits] if batch_claim(batch: batch) == receipt[:sources]

                current = batch.size == receipt[:sources].size && batch.zip(receipt[:sources]).all? do |row, expected|
                  row.first == expected.first && (!expected[2] || row[3]&.first(2) == expected[2].first(2))
                end
                [current ? :source_policy_changed : [], limits]
              end

              # Recover the submitted claim before admitting a different window.
              # Input limits describe the completed request; output limits and
              # public-source screening still use the current policy.
              def receipt_sources(receipt:, traces:, store:, limits:, **)
                claimed = receipt.fetch(:sources).to_h { |row| [row.first, row] }
                rows = receipt_agenda_rows(claimed: claimed, traces: traces, store: store)
                selected = rows.each_with_object({}) do |trace, found|
                  row = source(trace: trace, cursor: nil, limits: limits) { next }
                  expected = row && claimed[row.first]
                  next unless expected && expected[2]

                  row[-1] = row[1] if row[1] && Digest::SHA256.hexdigest(row[1]) == expected.last
                  found[row.first] = row
                end
                journals = claimed.values.reject { |row| row[2] }.map(&:first)
                Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.pending(
                  scope: @scope, cursor: @frontier, limit: journals.size, keys: journals, source_bytes: limits[:source_bytes]
                ).each { |key, text| selected[key] = [key, nil, nil, nil, text] }
                return [] unless selected.size == claimed.size

                claimed.each_key.map { |key| selected.fetch(key) }
              end

              def receipt_agenda_rows(claimed:, traces:, store:, **)
                agenda = claimed.values.select { |row| row[2] }
                @windowed = false
                return [] if agenda.empty?

                stamps = agenda.map { |row| row.first.partition('-').first }.uniq.sort
                if store.respond_to?(:dream_agenda_traces)
                  page = store.dream_agenda_traces(since: utc_time(stamp: stamps.first), scopes: [@scope, nil])
                  @windowed = !page.nil?
                  rows = question_rows(store: store, stamps: stamps, scopes: [@scope, nil]) if @windowed
                end
                rows ||= agenda.filter_map { |row| store.trace(trace_id: row[2].first) } if store.respond_to?(:trace)
                rows || traces
              end

              # Retry excess summaries against fewer whole notes. Keep enough
              # pending notes for the next batch whenever a split is possible.
              def ordered_prefix(batch:, available:, correction:, **)
                minimum = @limits[:min_batch_size]
                return batch if available < minimum * 2

                batch = batch.first([minimum, @limits[:max_summaries_per_batch]].max) if correction == :summary_count
                tail = available - batch.size
                return batch if tail.zero? || tail >= minimum

                batch.first(available - minimum)
              end

              def enabled?
                @dream[:journal_enabled] && @limits[:enabled]
              end

              def incomplete_batch(progress:, batch:, pending:, **)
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

              def files(count:, scopes: @scopes, **)
                return [] unless File.directory?(@directory)

                pattern = /\Acompact-#{Regexp.union(scopes)}-\d{8}_\d{6}_\d{6}-[a-f0-9]{64}(?:-q\d+)?\.md\z/
                entries = Dir.each_child(@directory).lazy.grep(pattern).select { |name| File.lstat(File.join(@directory, name)).file? }
                entries.max_by(count) do |name|
                  cursor, _, serial = name.split('-', 3).last.partition('-q')
                  [cursor.delete_suffix('.md'), serial.to_i]
                end
              end

              def checkpoint(scopes:, **)
                latest = files(count: 1, scopes: scopes).first
                latest.split('-', 3).last.partition('-q').first.delete_suffix('.md') if latest
              end

              def sources(traces:, store:, **, &)
                cursor = checkpoint(scopes: [@scope])
                @frontier = cursor
                capacity = @limits[:batch_size] * @limits[:max_batches_per_cycle]
                # Look ahead one minimum group so a full window cannot strand
                # a short tail. The per-call and per-cycle budgets still apply.
                capacity += @limits[:min_batch_size] if @limits[:min_batch_size] > 1
                pending = pending_agenda(traces: traces, store: store, cursor: cursor, capacity: capacity, &)
                journals = Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.pending(
                  scope: @scope, cursor: cursor, limit: capacity
                ).map { |key, text| [key, nil, nil, nil, text] }
                log.debug { "action=select_compaction_sources agenda=#{pending.size} journals=#{journals.size} capacity=#{capacity} resumed=#{!cursor.nil?}" }
                selected = candidate_window(rows: pending + journals, capacity: capacity, &)
                log.debug { "action=compact_history pending=#{selected.size} batch_size=#{@limits[:batch_size]} min_batch=#{@limits[:min_batch_size]}" }
                selected
              end

              # A review window can start anywhere in the backlog. Always
              # compact from the saved cursor and include every tie at the
              # final microsecond before applying the digest tie-breaker.
              def pending_agenda(traces:, store:, cursor:, capacity:, **, &)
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

              def utc_time(stamp:, **)
                Time.strptime("#{stamp} +0000", '%Y%m%d_%H%M%S_%N %z').utc
              end

              # Reuse the current page for consecutive timestamps. Seek again
              # across gaps instead of scanning an old backlog after an erasure.
              def question_rows(store:, stamps:, scopes:, **)
                Enumerator.new do |output|
                  pending = stamps.uniq.sort
                  until pending.empty?
                    rows = store.dream_agenda_traces(since: utc_time(stamp: pending.first), scopes: scopes)
                    rows.each do |trace|
                      stamp = trace[:created_at].to_time.getutc.strftime('%Y%m%d_%H%M%S_%6N')
                      pending.shift if pending[1] == stamp
                      break unless pending.first == stamp

                      output << trace
                    end
                    pending.shift
                  end
                end.lazy
              end

              def ordered_agenda(rows:, cursor:, capacity:, **, &)
                candidates = rows.lazy.filter_map { |trace| source(trace: trace, cursor: cursor, &) }
                ordered = candidates.chunk { |key, _| key.partition('-').first }.flat_map { |_, group| group.sort_by!(&:first) }
                candidate_window(rows: ordered, capacity: capacity, ordered: true, &)
              end

              # When the oldest questions cannot form a minimum batch,
              # refill their slots before stopping at the per-cycle limit.
              def candidate_window(rows:, capacity:, ordered: false, **, &)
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

              def source(trace:, cursor:, legacy: cursor, limits: @limits, **, &)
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

                note = agenda_note(payload: payload, key: key, digest: digest, resumed: resumed, limits: limits, &)
                return unless note

                # Match the evidence itself. Ordinary reinforcement and
                # decay do not change what the model was asked to review.
                fields = trace.slice(:trace_type, :origin, :domain_tags, :content_payload)
                # The same record can lose a screened field during the call.
                reference = [trace[:trace_id], Digest::SHA256.hexdigest(json_dump(fields)), Digest::SHA256.hexdigest(note.last)]
                [key, note.first, digest, reference, note.last]
              end

              def current_reflections?(batch:, limits: @limits, **)
                journals = batch.filter_map { |key, _, _, ref, text| [key, text] unless ref }
                return true if journals.empty?

                journals == Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal.pending(
                  scope: @scope, cursor: @frontier, limit: journals.size, recheck: true,
                  keys: journals.map(&:first), source_bytes: limits[:source_bytes]
                )
              end

              def current_sources?(batch:, traces:, store:, limits: @limits, **)
                return false unless current_reflections?(batch: batch, limits: limits)

                remaining = batch.filter_map { |key, _, _, ref, _| [key, ref] if ref }.to_h
                return true if remaining.empty?

                if @windowed
                  stamps = remaining.keys.map { |key| key.partition('-').first }
                  rows = question_rows(store: store, stamps: stamps, scopes: [@scope, nil])
                elsif store.respond_to?(:trace)
                  rows = remaining.values.filter_map { |id, _| store.trace(trace_id: id) }
                end
                (rows || traces).each do |trace|
                  current = source(trace: trace, cursor: nil, limits: limits) { next }
                  next unless current && remaining[current.first] == current[3]

                  remaining.delete(current.first)
                  return true if remaining.empty?
                end
                false
              end

              # Keep one cursor per proposal. A question can survive without
              # its context, but a clipped question could reverse the check.
              def agenda_note(payload:, key:, digest:, resumed:, limits: @limits, **)
                question = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.historical_excerpt(
                  text: payload[:question], limit: nil
                )
                description = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.historical_excerpt(
                  text: payload[:description], limit: limits[:source_bytes]
                )
                return [nil, description] if question.empty? && !resumed && !description.empty?
                return if question.empty?

                if limits[:source_bytes] && question.bytesize > limits[:source_bytes]
                  yield :question_source_bytes, key, digest
                  return
                end
                if limits[:prompt_bytes] && prompt_size(sources: [question], limits: limits) > limits[:prompt_bytes]
                  yield :question_prompt_bytes, key, digest
                  return
                end

                note = [question, description].reject(&:empty?).uniq.join("\n")
                note = question if limits[:source_bytes] && note.bytesize > limits[:source_bytes]
                [question, note]
              end

              def retain!(progress:, reason:, key:, digest:, **)
                @questions.hold(key: key, digest: digest, reason: reason)
                counts = progress[:retained] ||= Hash.new(0)
                counts[reason] += 1
                return unless counts[reason] == 1

                log.warn do
                  "action=compact_history status=retained reason=#{reason} source_bytes=#{@limits[:source_bytes]} prompt_bytes=#{@limits[:prompt_bytes]}"
                end
              end

              def prompt_size(sources:, limits: @limits, **)
                Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.compaction_prompt(sources: sources, limits: limits).bytesize
              end

              def limited_batch(pending:, progress:, **)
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
              def fit_minimum!(pending:, **)
                count = @limits[:min_batch_size]
                pending.size.times do
                  group = pending.first(count)
                  break if group.size < count || prompt_size(sources: group.map(&:last)) <= @limits[:prompt_bytes]

                  if prompt_size(sources: group.map { |row| row[1] || row.last }) <= @limits[:prompt_bytes]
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

              def commit!(batch:, summaries:, receipt:, **)
                with_receipt_lock(wait: true) do |current|
                  next false unless current[:state] == 'complete' && current[:attempt] == receipt[:attempt]

                  # Keep the forward cursor when replaying retained questions.
                  cursor = [@frontier, batch.last.first].compact.max
                  suffix, records = @questions.changes(batch: batch)
                  name = "compact-#{@scope}-#{cursor}#{suffix}.md"
                  path = File.join(@directory, name)
                  save_receipt!(receipt: current.merge(output: name, generation: current.fetch(:generation) + 1))
                  Tempfile.create('summary', @directory) do |file|
                    file.puts '# Dream compaction', "<!-- Compaction attempt: #{receipt.fetch(:attempt)} -->", *records,
                              '', "Derived from #{batch.size} previous dream notes.", ''
                    summaries.each { |line| file.puts "- #{line}" }
                    file.flush
                    file.fsync
                    file.close
                    File.rename(file.path, path)
                  end
                  @frontier = cursor
                  save_receipt!(receipt: { state: 'idle', generation: @receipt_generation + 1 })
                  true
                end
              end
            end
          end
        end
      end
    end
  end
end
