# frozen_string_literal: true

require 'date'
require 'digest/sha2'
require 'legion/extensions/agentic/imagination/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module Evidence
              # Only projections visible in the current public trace store belong in
              # the background journal. Personal records use GAIA's scoped narrator.
              PRIVATE_FIELDS = %i[identity principal_id agent_id owner owner_id user_id partner_id conversation_id exchange_id
                                  context_key raw_input prompt messages credential token].freeze
              WORK_TYPES = %i[episodic procedural].freeze
              LOCAL_ORIGINS = %i[direct_experience imprint].freeze
              PARTNER_FIELDS = %i[preference corrected_constraint correction goal objective next_check decision feedback outcome].freeze
              CONTENT_FIELDS = (PARTNER_FIELDS + %i[summary topic description text event task question action content observation]).freeze

              class << self
                def select(traces:, unresolved:, history:, now: Time.now.utc, **)
                  config = Legion::Extensions::Agentic::Imagination.settings[:dream][:context]
                  validate!(config: config)
                  interests = recent_context(traces: traces, config: config)
                  cues = terms(text: normalize(text: interests.join(' ')))
                  seen = {}
                  window = history.last(config[:selection_window])
                  window.each_with_index do |entry, index|
                    entry[:signatures].each { |key| seen[key] = (index + 1).fdiv(window.size) }
                  end
                  open_ids = unresolved.to_set { |trace| trace[:trace_id] }
                  chosen = select_records(traces: traces, open_ids: open_ids, cues: cues, seen: seen, config: config, now: now)
                  selected = chosen.map { |row| row[:trace] }
                  signatures = chosen.map { |row| row[:signature] }
                  signatures.concat(interests.map { |text| Digest::SHA256.hexdigest(normalize(text: text)) }).uniq!
                  {
                    evidence:            selected,
                    unresolved_traces:   selected.select { |trace| open_ids.include?(trace[:trace_id]) },
                    signatures:          signatures,
                    partner_context:     interests,
                    previous_narrations: history.last(config[:history_limit]).filter_map { |entry| entry[:narrative] },
                    new_evidence_count:  signatures.count { |key| !seen.key?(key) }
                  }
                end

                def validate!(config:, **)
                  %i[trace_limit recent_limit history_limit selection_window].each do |key|
                    raise ArgumentError, "invalid dream context #{key}" unless config[key].is_a?(Integer) && config[key] >= 0
                  end
                  validate_sizes!(config: config)
                  weights = config[:weights]
                  values = %i[relevance recency novelty].map { |key| weights.fetch(key) }
                  return if values.all? { |v| v.is_a?(Numeric) && v.real? && v.finite? && v.between?(0, 1) } && values.sum.positive?

                  raise ArgumentError, 'invalid dream context weights'
                end

                def clip(text:, limit:, **)
                  return '' unless text.is_a?(String) && text.valid_encoding?

                  return text.strip if limit.nil?

                  text.byteslice(0, limit).scrub('').strip
                end

                def excerpt(trace:, limit:, fields: CONTENT_FIELDS, **)
                  return unless public_input?(trace: trace)

                  text = describe(payload: trace[:content_payload], limit: limit, fields: fields)
                  text unless text.empty?
                end

                def private_fields?(payload:, **)
                  PRIVATE_FIELDS.any? { |key| payload.key?(key) || payload.key?(key.to_s) }
                end

                def public_input?(trace:, **)
                  return false if %i[firmware identity].include?(trace[:trace_type]) || trace[:storage_tier] == :erased

                  payload = trace[:content_payload]
                  if payload.is_a?(Hash)
                    return false if payload.key?(:dream_agenda) || payload.key?('dream_agenda')
                    return false if private_fields?(payload: payload)
                    return false if %w[llm dream].include?((payload[:source] || payload['source']).to_s)
                  end
                  Array(trace[:domain_tags]).none? { |tag| tag.to_s.match?(/\A(?:dream:|partner:|owner:|partner_interaction\z)/i) }
                end

                private

                def validate_sizes!(config:, **)
                  %i[trace_bytes history_bytes prompt_bytes half_life_seconds].each do |key|
                    value = config[key]
                    next if key != :half_life_seconds && value.nil?

                    raise ArgumentError, "invalid dream context #{key}" unless value.is_a?(Integer) && value.positive?
                  end
                end

                # Order by the best possible rank before reading any text. An
                # unseen exact match is an upper bound because all weights are
                # nonnegative. Continue past duplicates and private records.
                def select_records(traces:, open_ids:, cues:, seen:, config:, now:)
                  limit = config[:trace_limit]
                  return [] if limit.zero?

                  ordered = ranked_candidates(traces: traces, open_ids: open_ids, cues: cues, config: config, now: now)
                  chosen = {}
                  excerpts = {}
                  floor = nil
                  ordered.reverse_each do |bound, trace|
                    break if floor && (bound <=> floor) <= 0
                    break if Legion::Settings[:client][:shutting_down]

                    row = score_candidate(trace: trace, age: -bound[2], cues: cues, seen: seen, config: config, excerpts: excerpts)
                    next unless row
                    next if floor && (row[:rank] <=> floor) <= 0

                    floor = retain!(chosen: chosen, row: row, limit: limit)
                  end
                  chosen.values.sort_by { |row| row[:rank] }.reverse
                end

                def ranked_candidates(traces:, open_ids:, cues:, config:, now:)
                  maximum_overlap = 1.0 unless cues.empty?
                  at = now.to_f
                  traces.filter_map do |trace|
                    next unless open_ids.include?(trace[:trace_id]) || (WORK_TYPES.include?(trace[:trace_type]) && LOCAL_ORIGINS.include?(trace[:origin]))

                    bound = rank(trace: trace, age: at - timestamp(trace: trace), overlap: maximum_overlap, seen: 0.0, config: config)
                    [bound, trace]
                  end.sort_by!(&:first)
                end

                def score_candidate(trace:, age:, cues:, seen:, config:, excerpts:)
                  text = excerpt(trace: trace, limit: config[:trace_bytes])
                  return unless text

                  # Cues are constant for this selection. Only reuse text-derived
                  # values after visibility checks, never the rank or trace ID.
                  key = [text.encoding, text]
                  signature, overlap = excerpts.fetch(key) do
                    normalized = normalize(text: text)
                    match = (terms(text: normalized) & cues).size.fdiv(cues.size) unless cues.empty?
                    excerpts.shift if excerpts.size >= config[:trace_limit]
                    excerpts[key] = [Digest::SHA256.hexdigest(normalized), match]
                  end
                  score = rank(trace: trace, age: age, overlap: overlap, seen: seen.fetch(signature, 0.0), config: config)
                  sample = trace.slice(:trace_id, :trace_type, :strength, :emotional_valence, :emotional_intensity, :confidence)
                  { rank: score, trace: sample.merge(content_payload: text), signature: signature }
                end

                def retain!(chosen:, row:, limit:)
                  other = chosen[row[:signature]]
                  chosen[row[:signature]] = row if !other || (row[:rank] <=> other[:rank]).positive?
                  return if chosen.size < limit

                  if chosen.size > limit
                    weakest = chosen.min_by { |_key, item| item[:rank] }
                    chosen.delete(weakest.first)
                  end
                  chosen.values.map { |item| item[:rank] }.min
                end

                def recent_context(traces:, config:)
                  return [] if config[:recent_limit].zero?

                  signals = {}
                  traces.each do |trace|
                    payload = trace[:content_payload]
                    next unless payload.is_a?(Hash) && LOCAL_ORIGINS.include?(trace[:origin])
                    next unless PARTNER_FIELDS.any? { |key| payload.key?(key) || payload.key?(key.name) }

                    text = excerpt(trace: trace, limit: config[:trace_bytes], fields: PARTNER_FIELDS)
                    next unless text

                    signals[text] = [signals[text], timestamp(trace: trace)].compact.max
                  end
                  signals.max_by(config[:recent_limit]) { |text, at| [at, text] }.map(&:first)
                end

                def describe(payload:, limit:, fields: CONTENT_FIELDS)
                  return clip(text: payload, limit: limit) if payload.is_a?(String)
                  return '' unless payload.is_a?(Hash)

                  parts = fields.filter_map do |key|
                    text = clip(text: payload[key] || payload[key.to_s], limit: limit)
                    "#{key}: #{text}" unless text.empty?
                  end
                  clip(text: parts.join(' | '), limit: limit)
                end

                def timestamp(trace:)
                  [trace[:created_at], trace[:last_reinforced]].filter_map do |time|
                    time.to_time.to_f if time.is_a?(Time) || time.is_a?(DateTime)
                  end.max.to_f
                end

                def normalize(text:)
                  return text.downcase(:ascii).tr_s(" \t\n\v\f\r", ' ').strip if text.encoding == Encoding::UTF_8 && text.ascii_only?

                  text.unicode_normalize(:nfkc).downcase(:fold).gsub(/[[:space:]]+/, ' ').strip
                end

                def terms(text:)
                  text.scan(/[\p{L}\p{M}\p{N}]+/).uniq
                end

                def rank(trace:, age:, overlap:, seen:, config:)
                  signal = [trace[:strength].to_f, trace[:emotional_intensity].to_f].max.clamp(0.0, 1.0)
                  relevance = trace[:unresolved] == true ? 1.0 : signal
                  relevance = (relevance + overlap) / 2 if overlap
                  recency = 0.5**([age, 0.0].max / config[:half_life_seconds])
                  weights = config[:weights]
                  score = (relevance * weights[:relevance]) + (recency * weights[:recency]) + ((1 - seen) * weights[:novelty])
                  # Rank by evidence, with stable ties independent of insertion order.
                  fresh = weights[:novelty].positive? && seen.zero? ? 1 : 0
                  [fresh, score, -age, trace[:trace_id].to_s]
                end
              end
            end
          end
        end
      end
    end
  end
end
