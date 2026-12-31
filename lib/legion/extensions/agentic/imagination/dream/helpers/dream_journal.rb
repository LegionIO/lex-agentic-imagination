# frozen_string_literal: true

require 'fileutils'
require 'tempfile'
require 'time'
require 'legion/json'
require 'legion/json/helper'
require 'legion/extensions/agentic/imagination/dream/helpers/evidence'
require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/settings'
require 'legion/extensions/agentic/imagination/dream/helpers/llm_enhancer'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module DreamJournal
              extend Legion::Logging::Helper
              extend Legion::JSON::Helper

              module_function

              # Scope the file names by instance and Memory partition. A legacy
              # journal has no trustworthy scope and is never sent to a model.
              def scope(partition:, **)
                Digest::SHA256.hexdigest(json_dump([Legion::Settings[:client][:name], partition]))
              end

              def recent(scope:, partition: nil, **)
                dream = Legion::Extensions::Agentic::Imagination.settings[:dream]
                return [] unless dream[:journal_enabled]

                validate_item_size!(limit: dream[:journal_item_bytes])
                limits = dream[:context]
                return [] unless limits[:history_limit].positive?

                Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.validate!(config: limits)

                directory = File.expand_path(dream[:journal_directory])
                return [] unless File.directory?(directory)

                scopes = history_scopes(scope: scope, partition: partition)
                names = journal_files(directory: directory, scopes: scopes).max([limits[:history_limit], limits[:selection_window]].max)
                entries = names.reverse.filter_map do |name|
                  read_entry(path: File.join(directory, name), narrative_bytes: limits[:history_bytes])
                rescue IOError, SystemCallError => e
                  handle_exception(e, level: :warn, operation: :read_dream_entry)
                  nil
                end
                log.debug do
                  "action=read_dream_history files=#{names.size} eligible=#{entries.size} " \
                    "narrations=#{entries.count { |row| row[:narrative] }} excerpts=#{entries.count { |row| row[:excerpt] }}"
                end
                entries
              rescue IOError, SystemCallError => e
                handle_exception(e, level: :warn, operation: :read_dream_history)
                []
              end

              # Only a bound host identity can establish that the two runtime
              # modes refer to the same owner, machine and Memory partition.
              def history_scopes(scope:, partition:, **)
                return [scope] unless partition && defined?(Legion::Identity::Process) && defined?(Legion::Mode)

                identity = Legion::Identity::Process
                return [scope] unless identity.resolved? && %i[agent infra].include?(identity.mode)

                name = Legion::Settings[:client][:name]
                return [scope] unless name == identity.queue_prefix && scope == self.scope(partition: partition)

                mode, suffix = name.split('.', 2)
                return [scope] unless mode == identity.mode.to_s && suffix

                alternate = mode == 'agent' ? "infra.#{suffix}" : "agent.#{suffix}"
                [scope, Digest::SHA256.hexdigest(json_dump([alternate, partition]))]
              end

              def journal_files(directory:, scopes:)
                pattern = /\Adream-\d{4}-\d\d-\d\d_\d{6}_\d{9}-#{Regexp.union(scopes)}\.md\z/
                Dir.each_child(directory).lazy.select { |name| name.valid_encoding? && pattern.match?(name) }
              end
              private_class_method :journal_files

              # Read only the evidence header of earlier journals. Keep just
              # the most recent matching time for each requested digest.
              def reviewed(scopes:, signatures:, since:, **)
                dream = Legion::Extensions::Agentic::Imagination.settings[:dream]
                window = dream[:context][:selection_window]
                return {} unless dream[:journal_enabled] && window.positive? && dream[:context][:history_limit].positive?
                return {} if signatures.empty?

                directory = File.expand_path(dream[:journal_directory])
                return {} unless File.directory?(directory)

                earliest = Time.at(since).utc.strftime('dream-%Y-%m-%d_%H%M%S_%9N')
                files = journal_files(directory: directory, scopes: scopes).select { |name| name >= earliest }.to_a
                return {} if files.size <= window

                matches = {}
                files.sort![0...-window].reverse_each do |name|
                  break if matches.size == signatures.size || Legion::Settings[:client][:shutting_down]

                  keys = matching_signatures(path: File.join(directory, name), signatures: signatures)
                  next if keys.empty?

                  stamp = name.rpartition('-').first.delete_prefix('dream-')
                  at = Time.strptime("#{stamp} +0000", '%Y-%m-%d_%H%M%S_%N %z').to_f
                  keys.each { |key| matches[key] ||= at }
                end
                log.debug { "action=reviewed_sources requested=#{signatures.size} known=#{matches.size} older_files=#{files.size - window}" }
                matches
              end

              def matching_signatures(path:, signatures:)
                return [] unless File.lstat(path).file?

                keys = File.open(path, File::RDONLY | File::NOFOLLOW) { |file| read_signatures(file: file) }
                Array(keys).select { |key| signatures.include?(key) }
              end
              private_class_method :matching_signatures

              def pending(scope:, cursor:, limit:, recheck: false, keys: nil,
                          source_bytes: Legion::Extensions::Agentic::Imagination.settings[:dream][:compaction][:source_bytes], **)
                dream = Legion::Extensions::Agentic::Imagination.settings[:dream]
                return [] unless limit.positive? && dream[:journal_enabled] && dream[:context][:history_limit].positive?

                directory = File.expand_path(dream[:journal_directory])
                return [] unless File.directory?(directory)

                # Count usable reflections. A failed read must stop compaction
                # before a later file can advance the checkpoint past it.
                entries = pending_entries(directory: directory, scope: scope, cursor: cursor)
                entries = entries.select { |entry| keys.include?(entry.first) } if keys
                # An already completed request must validate its submitted
                # reflections before checkpointing, even while draining.
                entries.take_while { recheck || !Legion::Settings[:client][:shutting_down] }.filter_map do |key, name|
                  record = read_entry(path: File.join(directory, name), narrative_bytes: source_bytes)
                  [key, record[:narrative]] if record && record[:narrative]
                end.first(limit)
              end

              # Fixed-width filenames sort chronologically. Only names within
              # the same microsecond need the digest tie-breaker used by cursors.
              def pending_entries(directory:, scope:, cursor:)
                pattern = /\Adream-(\d{4}-\d\d-\d\d_\d{6}_\d{6})\d{3}-#{Regexp.escape(scope)}\.md\z/
                lower = cursor&.sub(/\A(\d{4})(\d\d)(\d\d)_(\d{6})_(\d{6})-.+\z/, 'dream-\1-\2-\3_\4_\5')
                names = Dir.each_child(directory).select { |name| (!lower || name >= lower) && name.valid_encoding? && pattern.match?(name) }
                names.sort!.lazy.chunk { |name| name[pattern, 1] }.flat_map do |stamp, group|
                  time = stamp.delete('-')
                  group.filter_map do |name|
                    key = "#{time}-#{Digest::SHA256.hexdigest(name)}"
                    [key, name] unless cursor && key <= cursor
                  end.sort_by!(&:first)
                end
              end
              private_class_method :pending_entries

              # The writer may have selected more traces under an earlier policy.
              def read_signatures(file:)
                return unless file.gets(96)&.start_with?('# Dream Cycle')

                header = file.gets
                return unless header&.valid_encoding?

                match = header.match(/\A<!-- Evidence: ([a-f0-9,]*) -->\n\z/)
                return unless match

                signatures = match[1].split(',', -1)
                signatures if signatures.all? { |signature| signature.size == 64 }
              end
              private_class_method :read_signatures

              def read_entry(path:, narrative_bytes:, **)
                return unless File.lstat(path).file?

                File.open(path, File::RDONLY | File::NOFOLLOW) do |file|
                  signatures = read_signatures(file: file)
                  next unless signatures

                  marker = "\n## Reflection\n\n"
                  next { signatures: signatures, narrative: nil } unless file.read(marker.bytesize) == marker

                  # Reflections can contain Markdown rules of their own.
                  separator = "\n\n---\n\n## Phase 1: Memory Audit"
                  reflection = file.gets(separator, narrative_bytes && (narrative_bytes + separator.bytesize))
                  complete = reflection&.end_with?(separator)
                  next unless complete || (reflection && narrative_bytes && reflection.bytesize >= narrative_bytes)

                  reflection = reflection.delete_suffix(separator)
                  text = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.historical_excerpt(
                    text: reflection.force_encoding('UTF-8').scrub(''), limit: narrative_bytes
                  )
                  entry = { signatures: signatures, narrative: text.empty? ? nil : text }
                  entry[:excerpt] = true if !complete || (narrative_bytes && reflection.bytesize > narrative_bytes)
                  entry
                end
              end
              private_class_method :read_entry

              def write_entry(results:, phase_data:, **)
                dream = Legion::Extensions::Agentic::Imagination.settings[:dream]
                unless dream[:journal_enabled]
                  log.debug { 'action=write_dream_journal status=skipped reason=disabled' }
                  return
                end

                directory = File.expand_path(dream[:journal_directory])
                FileUtils.mkdir_p(directory)

                timestamp = Time.now.utc.strftime('%Y-%m-%d_%H%M%S_%9N')
                key = phase_data.fetch(:journal_scope) { scope(partition: nil) }
                path = File.join(directory, "dream-#{timestamp}-#{key}.md")

                content = build_entry(results: results, phase_data: phase_data)
                Tempfile.create('dream', directory) do |file|
                  file.write(content)
                  file.close
                  File.rename(file.path, path)
                end

                log.info do
                  "[dream] journal written to #{path} bytes=#{content.bytesize} phases=#{results.size} signatures=#{Array(phase_data[:signatures]).size}"
                end
                path
              end

              def build_entry(results:, phase_data:, **)
                lines = ["# Dream Cycle — #{Time.now.utc.strftime('%Y-%m-%d %H:%M:%S UTC')}", "<!-- Evidence: #{Array(phase_data[:signatures]).join(',')} -->",
                         '']
                section_narrative(lines, results, phase_data)
                section_memory_audit(lines, results, phase_data)
                section_association_walk(lines, results, phase_data)
                section_contradiction_resolution(lines, results)
                section_identity_entropy(lines, results, phase_data)
                section_agenda(lines, results, phase_data)
                section_consolidation(lines, results)
                section_knowledge_promotion(lines, results)
                section_review(lines, results)
                section_summary(lines, results, phase_data)
                lines.join("\n")
              end

              def section_narrative(lines, results, phase_data)
                narrative = phase_data.fetch(:journal_narrative) do
                  return unless Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.available?

                  Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer.narrate_journal(results: results, phase_data: phase_data)
                end
                repeated = phase_data.dig(:prepared_narration, :reason) == :repeated_dream
                return unless narrative || repeated

                # Only a Reflection section is eligible for future prompts and
                # compaction. A repeat still commits this cycle's evidence.
                repeated ||= phase_data[:narration_signatures]&.include?(Digest::SHA256.hexdigest(narrative))
                log.debug { "action=journal_narration status=#{repeated ? :duplicate : :included} bytes=#{narrative.to_s.bytesize}" }
                lines << (repeated ? '## Journal note' : '## Reflection')
                lines << ''
                lines << (repeated ? 'The model repeated a recent reflection.' : narrative)
                lines << ''
                lines << '---'
                lines << ''
              end

              def section_memory_audit(lines, results, phase_data)
                audit = results[:memory_audit] || {}
                lines << '## Phase 1: Memory Audit'
                lines << ''
                lines << "- Traces decayed: #{audit[:decayed]}"
                lines << "- Traces pruned: #{audit[:pruned]}"
                lines << "- Tier migrations: #{audit[:migrated]}"
                lines << "- Consolidation candidates: #{audit[:consolidation_candidates]}"
                lines << "- Unresolved traces found: #{audit[:unresolved_count]}"
                lines << ''

                if phase_data[:verified_outcomes]&.any?
                  lines << '### Verified technical outcomes' << ''
                  phase_data[:verified_outcomes].each { |outcome| lines << "- #{outcome}" }
                  lines << ''
                end

                unresolved = Array(phase_data[:evidence])
                return unless unresolved.any?

                lines << '### Selected evidence'
                lines << ''
                unresolved.each do |t|
                  payload = extract_payload(t[:content_payload])
                  lines << "- **#{t[:trace_type]}** (#{t[:trace_id][0..7]}) " \
                           "strength=#{t[:strength]&.round(3)} valence=#{t[:emotional_valence]} " \
                           "intensity=#{t[:emotional_intensity]} confidence=#{t[:confidence]}"
                  lines << "  > #{payload}"
                end
                lines << "- New in this selection: #{phase_data[:new_evidence_count]}"
                lines << ''
              end

              def section_association_walk(lines, results, phase_data)
                walk = results[:association_walk] || {}
                lines << '## Phase 2: Association Walk'
                lines << ''
                lines << "- Start trace: #{walk[:start_trace]&.slice(0, 8) || 'none'}"
                walk_results = phase_data[:walk_results] || []
                lines << "- Paths found: #{walk_results.size}"
                limit = Legion::Extensions::Agentic::Imagination.settings[:dream][:context][:trace_limit]
                walk_results.first(limit).each do |wr|
                  path_str = wr[:path]&.map { |id| id[0..7] }&.join(' -> ')
                  lines << "  - novelty=#{wr[:novelty_score]&.round(3)}: #{path_str}"
                end
                lines << ''
              end

              def section_contradiction_resolution(lines, results)
                contra = results[:contradiction_resolution] || {}
                resolutions = contra[:resolutions] || []
                resolved_count = resolutions.count { |r| r[:resolution] == :resolved }
                unresolvable_count = resolutions.count { |r| r[:resolution] == :unresolvable }

                lines << '## Phase 3: Contradiction Resolution'
                lines << ''
                lines << "- Contradictions detected: #{contra[:detected]}"
                lines << "- Resolved: #{resolved_count}"
                lines << "- Unresolvable: #{unresolvable_count}"
                lines << ''

                return unless resolutions.any?

                limit = Legion::Extensions::Agentic::Imagination.settings[:dream][:context][:trace_limit]
                lines << '### Contradiction Details'
                lines << ''
                format_resolutions(lines, resolutions.first(limit))
                lines << ''
              end

              def section_identity_entropy(lines, results, phase_data)
                entropy = results[:identity_entropy_check] || phase_data[:entropy] || {}
                lines << '## Phase 4: Identity Entropy'
                lines << ''
                if entropy[:status] == :skipped
                  lines << "Skipped (#{entropy[:reason]})." << ''
                  return
                end
                lines << "- Classification: #{entropy[:classification]}"
                lines << "- Trend: #{entropy[:trend]}"
                lines << "- Entropy value: #{entropy[:entropy]&.round(4)}"
                lines << ''
              end

              def section_agenda(lines, results, phase_data)
                agenda = results[:agenda_formation] || {}
                lines << '## Phase 5: Agenda Formation'
                lines << ''
                lines << "- Total agenda items: #{agenda[:agenda_items]}"
                lines << ''

                agenda_items = phase_data[:agenda_snapshot] || []
                return unless agenda_items.any?

                agenda_items.group_by { |i| i[:type] }.each do |type, items|
                  lines << "### #{type} (#{items.size})"
                  lines << ''
                  items.each do |item|
                    lines << "- weight=#{item[:weight]&.round(3)}: #{agenda_text(content: item[:content])}"
                  end

                  lines << ''
                end
              end

              def section_consolidation(lines, results)
                commit = results[:consolidation_commit] || {}
                lines << '## Phase 6: Consolidation Commit'
                lines << ''
                lines << "- Traces written to memory: #{commit[:traces_written]}"
                lines << "- Dream store cleared: #{commit[:dream_store_cleared]}"
                lines << ''
              end

              def section_knowledge_promotion(lines, results)
                promo = results[:knowledge_promotion] || {}
                lines << '## Phase 7: Knowledge Promotion'
                lines << ''
                lines << if promo[:status] == :skipped
                           "- Skipped: #{promo[:reason]}"
                         else
                           "- Insights promoted to Apollo: #{promo[:promoted]}"
                         end
                lines << ''
              end

              def section_review(lines, results)
                if (reflection = results[:dream_reflection])
                  lines << '## Phase 8: Dream Reflection' << ''
                  lines << (reflection[:reflection] || "Skipped: #{reflection[:reason] || :no_dream_content}")
                  lines << ''
                end
                return unless (narration = results[:dream_narration])

                lines << '## Phase 9: Dream Narration' << ''
                if narration[:success]
                  lines << "- Source: #{narration[:source]}"
                  fields = narration.dig(:sections, :dream)
                  lines << "- Reviewed: #{fields.join(', ')}" if fields&.any?
                else
                  lines << "- #{narration[:status]}: #{narration[:reason]}"
                end
                lines << ''
              end

              def section_summary(lines, results, phase_data)
                audit = results[:memory_audit] || {}
                contra = results[:contradiction_resolution] || {}
                walk_results = phase_data[:walk_results] || []
                resolved = (contra[:resolutions] || []).count { |r| r[:resolution] == :resolved }

                lines << '---'
                lines << ''
                lines << '## Summary'
                lines << ''
                lines << '| Metric | Value |'
                lines << '|--------|-------|'
                lines << "| Traces decayed | #{audit[:decayed]} |"
                lines << "| Unresolved found | #{audit[:unresolved_count]} |"
                lines << "| Associations walked | #{walk_results.size} |"
                lines << "| Contradictions detected | #{contra[:detected]} |"
                lines << "| Contradictions resolved | #{resolved} |"
                lines << "| Agenda items formed | #{(results[:agenda_formation] || {})[:agenda_items]} |"
                lines << "| Traces consolidated | #{(results[:consolidation_commit] || {})[:traces_written]} |"
                lines << "| Knowledge promoted | #{(results[:knowledge_promotion] || {})[:promoted]} |"
              end

              def format_resolutions(lines, resolutions)
                resolutions.each do |r|
                  domain = r[:domain] ? " domain=#{r[:domain]}" : ''
                  valence = r[:valence_a] ? " (#{r[:valence_a]&.round(2)} vs #{r[:valence_b]&.round(2)})" : ''
                  lines << if r[:resolution] == :resolved
                             "- **resolved**:#{domain} winner=#{r[:winner_id]&.slice(0, 8)} loser=#{r[:loser_id]&.slice(0, 8)}#{valence}"
                           elsif r[:trace_ids]
                             "- **unresolvable**:#{domain} traces=#{r[:trace_ids].map { |id| id[0..7] }.join(', ')}#{valence}"
                           else
                             "- **unresolvable**:#{domain}#{valence}"
                           end
                  lines << "  > #{r[:reasoning][0..200]}" if r[:reasoning]
                end
              end

              def extract_payload(payload)
                case payload
                when String then payload
                when Hash
                  payload[:dream_agenda] ? "#{payload[:dream_agenda]}: #{payload.except(:dream_agenda)}" : payload.to_s
                else payload.to_s
                end
              end

              def validate_item_size!(limit:)
                raise ArgumentError, 'invalid dream.journal_item_bytes' unless limit.is_a?(Integer) && limit.positive?
              end
              private_class_method :validate_item_size!

              def agenda_text(content:, **)
                limit = Legion::Extensions::Agentic::Imagination.settings[:dream][:journal_item_bytes]
                validate_item_size!(limit: limit)
                fields = content.is_a?(Hash) ? content.slice(:question, :description).merge(content) : { nil => content }
                question = fields[:question]
                if question.is_a?(String) && question.bytesize > limit
                  log.warn { "action=dream_agenda status=retained reason=journal_item_bytes bytes=#{question.bytesize} limit=#{limit}" }
                  return Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.clip(
                    text: 'Question retained in Memory beyond the journal item limit.', limit: limit
                  )
                end

                # A question gets the first space, even when its field label
                # would exceed the remaining budget. Metadata follows it.
                text = +''
                fields.each do |key, value|
                  break if text.bytesize >= limit

                  prefix = key ? "#{', ' unless text.empty?}#{key}=" : ''
                  remaining = limit - text.bytesize - prefix.bytesize
                  return question.gsub(/\R/, ' ') if key == :question && question.is_a?(String) && question.bytesize > remaining
                  break unless remaining.positive?

                  part = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.clip(text: value.to_s, limit: remaining)
                  text << prefix << part.gsub(/\R/, ' ')
                end
                text
              end

              private_class_method :section_narrative, :section_memory_audit, :section_association_walk,
                                   :section_contradiction_resolution, :section_identity_entropy,
                                   :section_agenda, :section_consolidation, :section_knowledge_promotion,
                                   :section_summary, :section_review, :format_resolutions, :extract_payload,
                                   :agenda_text
            end
          end
        end
      end
    end
  end
end
