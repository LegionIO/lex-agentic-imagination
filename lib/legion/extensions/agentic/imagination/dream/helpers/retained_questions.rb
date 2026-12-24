# frozen_string_literal: true

require 'digest/sha2'
require 'legion/json/helper'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            # Only a successful batch can advance past an unsubmitted question.
            # Its own summary carries the receipt, never a copy of the question.
            class RetainedQuestions
              include Legion::JSON::Helper

              def initialize(directory:, scopes:, limits:, **)
                @limits = limits
                @held = {}
                @eligible = {}
                @serial = 0
                completed = Set.new
                pattern = /\Acompact-#{Regexp.union(scopes)}-\d{8}_\d{6}_\d{6}-[a-f0-9]{64}-q(\d+)\.md\z/
                Dir.each_child(directory) do |name|
                  match = pattern.match(name)
                  next unless match

                  @serial = [@serial, match[1].to_i].max
                  read(path: File.join(directory, name), completed: completed)
                end
                @eligible.reject! { |_, digest| completed.include?(digest) }
              end

              def reference(key:, payload:, **)
                return unless @limits[:source_bytes] || @limits[:prompt_bytes] || @eligible.key?(key)
                return unless payload[:question].is_a?(String) && payload[:question].valid_encoding?

                # Scope, location and original wording must still agree. An
                # edited or reassigned trace cannot inherit a previous receipt.
                words = payload.values_at(:question, :description).map { |value| Digest::SHA256.hexdigest(value) if value.is_a?(String) }
                Digest::SHA256.hexdigest(json_dump([key, payload[:dream_scope], payload[:dream_agenda], *words]))
              end

              def eligible?(key:, digest:, **)
                digest && @eligible[key] == digest
              end

              def earlier_times(frontier:, **)
                @eligible.each_key.filter_map do |key|
                  stamp = key.partition('-').first
                  stamp if stamp < frontier
                end.uniq.sort
              end

              def hold(key:, digest:, reason:, **)
                field = reason == :question_source_bytes ? :source_bytes : :prompt_bytes
                @held[key] = [digest, field, @limits.fetch(field), @limits[:min_batch_size]]
              end

              def restored(batch:, **)
                batch.filter_map do |row|
                  row.first if row[1] && eligible?(key: row.first, digest: row[2])
                end
              end

              def changes(batch:, **)
                # A rejected batch has no checkpoint. Restrict receipts to
                # omissions this successful batch actually crossed.
                held, later = @held.partition { |key, _| key <= batch.last.first }
                @held = later.to_h
                notes = held.map { |key, fields| "<!-- held-question #{key} #{fields.join(' ')} -->" }
                restored(batch: batch).each { |key| notes << "<!-- compacted-question #{@eligible.fetch(key)} -->" }
                @serial += 1
                [notes.empty? ? '' : "-q#{@serial}", notes]
              end

              private

              def read(path:, completed:)
                return unless File.lstat(path).file?

                File.open(path, File::RDONLY | File::NOFOLLOW) do |file|
                  next unless file.gets&.chomp == '# Dream compaction'

                  file.each_line do |line|
                    break unless line.start_with?('<!-- ')

                    if (match = /\A<!-- compacted-question ([a-f0-9]{64}) -->\z/.match(line.chomp))
                      completed.add(match[1])
                    else
                      read_hold(line: line.chomp)
                    end
                  end
                end
              end

              def read_hold(line:)
                record = /\A<!-- held-question (\d{8}_\d{6}_\d{6}-[a-f0-9]{64}) ([a-f0-9]{64}) (source_bytes|prompt_bytes) (\d+) (\d+) -->\z/.match(line)
                return unless record

                key, digest, field, prior, minimum = record.captures
                limit = @limits.fetch(field.to_sym)
                return if limit && limit <= prior.to_i && (field == 'source_bytes' || @limits[:min_batch_size] >= minimum.to_i)

                @eligible[key] = digest
              end
            end
          end
        end
      end
    end
  end
end
