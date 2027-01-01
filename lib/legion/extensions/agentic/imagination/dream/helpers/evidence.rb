# frozen_string_literal: true

require 'date'
require 'digest/sha2'
require 'legion/json/helper'
require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/settings'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            module Evidence
              extend Legion::JSON::Helper
              extend Legion::Logging::Helper

              # Only projections visible in the current public trace store belong in
              # the background journal. Personal records use GAIA's scoped narrator.
              PRIVATE_FIELDS = %i[identity principal_id agent_id owner owner_id user_id partner_id conversation_id exchange_id
                                  context_key raw_input prompt messages credential token].freeze
              WORK_TYPES = %i[episodic procedural].freeze
              LOCAL_ORIGINS = %i[direct_experience imprint].freeze
              PARTNER_FIELDS = %i[preference corrected_constraint correction goal objective next_check decision feedback outcome].freeze
              CONTENT_FIELDS = (
                Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence::PARTNER_FIELDS +
                  %i[summary topic description text event task question action content observation]
              ).freeze

              class << self
                def select(traces:, unresolved:, history:, history_ids: nil, now: Time.now.utc, **, &archive)
                  config = Legion::Extensions::Agentic::Imagination.settings[:dream][:context]
                  validate!(config: config)
                  window = history.last(config[:selection_window])
                  seen = recent_signatures(window: window)
                  backlog = Array(history_ids).to_h { |id| [id, nil] }
                  signals = recent_context(traces: traces, config: config)
                  open_ids = unresolved.to_set { |trace| trace[:trace_id] }
                  if archive && window.any? && window.size == config[:selection_window]
                    traces = unreviewed_sources(traces: traces, signals: signals, seen: seen, open_ids: open_ids, config: config, &archive)
                  end
                  interests = signals.keys
                  cues = terms(text: normalize(text: interests.join(' ')))
                  chosen, oversized = select_records(traces: traces, open_ids: open_ids, cues: cues, seen: seen, config: config, now: now, backlog: backlog)
                  narratives, signatures = narration_context(history: history, limit: config[:history_limit])
                  groups = { evidence: chosen, partner_context: interests, previous_narrations: narratives }
                  packed = pack(groups: groups, budget: config[:prompt_bytes], lock_evidence: false, ranked: true, source_table: {})
                  selection = admitted_selection(packed: packed || {}, open_ids: open_ids, seen: seen, history: history, signals: signals)
                  selection[:narration_signatures] = signatures
                  selection[:before_trace_id] = first_omission(backlog: backlog, signatures: selection[:signatures])
                  if selection[:new_evidence_count].zero?
                    unseen = oversized || chosen.any? { |row| !seen.key?(row[:signature]) } ||
                             (interests - selection[:partner_context]).any? { |text| !seen.key?(Digest::SHA256.hexdigest(normalize(text: text))) }
                    selection[:prompt_too_small] = true if !packed || unseen
                  end
                  log.debug { "action=select_evidence traces=#{traces.size} selection_window=#{window.size} oversized=#{oversized}" }
                  selection
                end

                def observation(trace:, **)
                  return unless trace.is_a?(Hash) && public_input?(trace: trace)

                  text = trace[:content_payload]
                  text = excerpt(trace: trace, limit: Legion::Extensions::Agentic::Imagination.settings[:dream][:context][:trace_bytes]) if text.is_a?(Hash)
                  return unless text.is_a?(String) && text.valid_encoding? && !text.empty? && (text.encoding == Encoding::UTF_8 || text.ascii_only?)

                  { kind: trace[:trace_type], evidence: text }
                end

                # Original references are never made from a sentence, dream,
                # relay or later reinforcement time.
                def source_occurrence(trace:, text: nil, **)
                  projection = observation(trace: trace)
                  return unless projection && trace[:trace_id]

                  { field: :observations, text: (text || projection.fetch(:evidence)).dup,
                    trace_ids: [trace.fetch(:trace_id).dup], basis: source_basis(trace: trace) }
                end

                def source_basis(trace:, **)
                  payload = trace[:content_payload]
                  basis = payload[:basis] || payload['basis'] if payload.is_a?(Hash)
                  return [] unless valid_basis?(basis: basis)

                  basis.map { |tuple| tuple.map(&:dup) }
                end

                def valid_basis?(basis:, **)
                  basis.is_a?(Array) && basis.all? do |tuple|
                    tuple.is_a?(Array) && tuple.size == 3 && tuple.zip([64, 320, 320]).all? do |value, maximum|
                      value.is_a?(String) && value.valid_encoding? && (value.encoding == Encoding::UTF_8 || value.ascii_only?) &&
                        !value.strip.empty? && value.bytesize <= maximum && !value.match?(/[[:cntrl:]]/)
                    end
                  end
                end

                def source_lineage(occurrences:, paths: [], **)
                  rows = Array(occurrences)
                  result = { source_trace_ids: rows.flat_map { |row| row.fetch(:trace_ids) }.uniq, source_paths: paths }
                  basis = rows.flat_map { |row| row.fetch(:basis) }.uniq
                  if rows.any? && rows.all? { |row| row[:basis].any? && valid_basis?(basis: row[:basis]) } && basis.size <= 6
                    result[:basis] = basis.map { |tuple| tuple.map(&:dup) }
                  end
                  result
                end

                def current_sources?(occurrences:, traces:, **)
                  return false if Array(occurrences).empty? || traces.any?(&:nil?)

                  occurrences == traces.map { |trace| source_occurrence(trace: trace) }
                end

                # A proposed check is never an observation, even when Memory
                # returns it alongside fresh traces after restarting the client.
                def prior_checks(traces:, scope:, newest_first: false, **)
                  dream = Legion::Extensions::Agentic::Imagination.settings[:dream]
                  limits = dream[:context]
                  limit = limits[:previous_checks_limit]
                  return [] unless dream[:journal_enabled] && limit.positive? && limits[:history_limit].positive?

                  proposals = traces.lazy.filter_map do |trace|
                    next unless trace[:trace_type] == :semantic

                    payload = agenda_content(trace: trace, scope: scope)
                    next unless payload

                    text = historical_excerpt(text: payload[:question] || payload[:description], limit: limits[:history_bytes])
                    [timestamp(trace: trace), text] unless text.empty?
                  end
                  rows = newest_first ? proposals.first(limit) : proposals.max_by(limit, &:first)
                  rows.map(&:last).uniq.reverse
                end

                def agenda_content(trace:, scope:, legacy: false, **)
                  payload = trace[:content_payload]
                  return unless payload.is_a?(Hash) && payload[:dream_agenda]
                  return unless payload.key?(:dream_scope) ? Array(scope).include?(payload[:dream_scope]) : legacy
                  return if trace[:storage_tier].to_s == 'erased' || private_fields?(payload: payload)

                  tags = Array(trace[:domain_tags])
                  return unless tags.include?("dream:#{payload[:dream_agenda]}")
                  return if tags.any? { |tag| tag.to_s.match?(/\A(?:owner:|partner:|partner_interaction\z)/i) }

                  payload
                end

                # Give Self and Language the selected observations and proposals
                # in their native fields. No raw trace, subject ID or score is a fact.
                def review(data:, **)
                  gaps, suggestions = Array(data[:agenda_snapshot]).partition { |item| item[:type] == :architectural_gap }
                  observations = Array(data[:evidence]).filter_map { |row| observation(trace: row)&.fetch(:evidence) }
                  checks = suggestions.filter_map { |row| row.dig(:content, :description) }
                  questions = review_questions(data: data, gaps: gaps)
                  reports, measured = technical_notes(gaps: gaps)
                  outcomes = Array(data[:verified_outcomes]) + measured
                  hypotheses = Array(data[:previous_checks]) + reports + Array(data[:forecast_hypotheses])
                  conflicts = Array(data[:contradictions]).filter_map do |row|
                    row[:reasoning] if row[:resolution] == :unresolvable
                  end
                  { observations: observations, next_checks: checks, questions: questions, conflicts: conflicts, outcomes: outcomes,
                    memories: Array(data[:partner_context]), hypotheses: hypotheses }
                    .transform_values { |rows| rows.grep(String).reject(&:empty?).uniq }.reject { |_key, rows| rows.empty? }
                end

                def growth_signature(content:, **)
                  measured = content.slice(:gap_name, :model, :coverage, :missing, :evidence)
                  Digest::SHA256.hexdigest(json_dump({ architectural_gap: measured }))
                end

                # A bare recovery receipt has already been acknowledged. New
                # workflow reviews also record that their comparison was checked.
                # This makes a later verified grade distinguishable from an
                # upgrade that merely re-reads the same receipt.
                def recovery_receipts(row:, recording:, **)
                  receipt = row.fetch(:recovery_id)
                  return [receipt] unless row[:recovery_task_id]

                  linked = Digest::SHA256.hexdigest(json_dump({ workflow_review: receipt }))
                  unless row[:challenge_id] && row[:challenge_outcome] && row[:predicted_outcome] && row[:observed_outcome]
                    return recording ? [receipt, linked] : [receipt]
                  end

                  pair = row.slice(:recovery_id, :predicted_outcome, :observed_outcome, :challenge_outcome)
                  grade = Digest::SHA256.hexdigest(json_dump({ delivery_forecast: pair }))
                  [receipt, linked, grade]
                end

                def reviewed_recovery?(row:, reviewed:, **)
                  receipt, linked, grade = recovery_receipts(row: row, recording: false)
                  return false unless reviewed.include?(receipt)
                  return true unless grade && reviewed.include?(linked)

                  reviewed.include?(grade)
                end

                # A comparison covers its underlying history. Only a plain
                # history consults that marker. A new comparison still needs
                # its own review, even when the question stays the same.
                def growth_receipts(content:, recording:, **)
                  receipts = [growth_signature(content: content)]
                  history = content[:evidence]
                  if recording && content[:model] == :workflow_execution && history.is_a?(Hash) && history[:challenge_id]
                    # Re-reading fewer fields of the same challenge is not
                    # another delivery. Preserve the full receipt so that new
                    # evidence and corrections still get an independent review.
                    comparison = history.except(:observed_outcome)
                    variants = [comparison, comparison.except(:predicted_outcome), comparison.except(:challenge_outcome),
                                comparison.except(:predicted_outcome, :challenge_outcome)]
                    variants.uniq.each { |row| receipts << growth_signature(content: content.merge(evidence: row)) }
                    return receipts.uniq
                  end
                  return receipts unless content[:model] == :repository_history && history.is_a?(Hash)

                  comparison = history[:comparison]
                  if recording
                    return receipts unless comparison.is_a?(Hash) && !comparison[:evidence_id].to_s.empty?
                  elsif comparison
                    return receipts
                  end

                  subject = comparison ? growth_signature(content: content.merge(evidence: history.except(:comparison))) : receipts.first
                  receipts << Digest::SHA256.hexdigest(json_dump({ compared_history: subject }))
                end

                # Selection shares space with recent history. Both requests keep
                # those observations and cues ahead of any later phase outputs.
                def pack(groups:, budget:, lock_evidence: true, ranked: false, capacities: {}, sources: {}, source_table: nil, **, &measure)
                  return whole_groups(groups: groups, capacities: capacities) if budget.nil? && source_table.nil?
                  return if budget && budget < 2

                  remaining = budget ? budget - 2 : Float::INFINITY # outer braces
                  packed = {}
                  # A single digit and two brackets occupy three bytes in
                  # compact JSON. Some adapters also add layout at each depth.
                  measured = {} if budget && json_dump([0]).bytesize > 3
                  packing_order(groups: groups, lock_evidence: lock_evidence).each do |batch|
                    each_candidate(groups: batch, packed: packed, capacities: capacities) do |key, row|
                      candidate, source, label = packing_candidate(row: row, key: key, ranked: ranked, sources: sources, source_table: source_table)
                      size = packing_size(row: candidate, key: key, ranked: ranked, packed: packed, labelled: !label.nil?, &measure)
                      next if size > remaining

                      if measured
                        projection = projected_payload(groups: measured, key: key, row: candidate, ranked: ranked)
                        next if json_dump(projection).bytesize > budget

                        measured = projection
                      end

                      (packed[key] ||= []) << candidate
                      source_table[label] = source if label
                      remaining -= size
                    end
                  end
                  packed[:previous_narrations]&.reverse!
                  packed
                end

                def packing_candidate(row:, key:, ranked:, sources:, source_table:, **)
                  source = source_table && (ranked && key == :evidence ? {} : sources[row])
                  label = source ? "s#{source_table.size + 1}" : nil
                  [label ? row.merge(source_key: label) : row, source, label]
                end

                def packing_size(row:, key:, ranked:, packed:, labelled:, **, &measure)
                  value = packed_value(row: row, ranked: ranked && key == :evidence)
                  size = key == :evidence && measure && !labelled ? yield(row) : json_dump(value).bytesize
                  size += group_bytes(key: key) unless packed.key?(key)
                  size += 1 unless packed.empty? # comma between groups or array items
                  size
                end

                # Settings can change between the agenda and journal calls.
                # Earlier admissions must still fit before a receipt is spent.
                def measurements_fit?(groups:, packed:, **)
                  return false unless groups[:workflow_reviews] == packed[:workflow_reviews]
                  return false unless Array(groups[:verified_outcomes]) == Array(packed[:verified_outcomes])

                  proposed = Array(groups[:proposed_checks]).select { |row| measured_check?(row: row) }
                  proposed == Array(packed[:proposed_checks]).select { |row| measured_check?(row: row) }
                end

                def validate!(config:, **)
                  %i[trace_limit recent_limit history_limit selection_window previous_checks_limit].each do |key|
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

                # Earlier journals may predate the result policy used by
                # Language. Keep their evidence checkpoints without replaying
                # ineligible generated text. Defense 0.1.13 added this check.
                def historical_excerpt(text:, limit:, **)
                  return '' unless text.is_a?(String) && text.valid_encoding?

                  if defined?(Legion::Extensions::Agentic::Defense::EpistemicVigilance.eligible_result?) &&
                     !Legion::Extensions::Agentic::Defense::EpistemicVigilance.eligible_result?(text: text)
                    return ''
                  end

                  clip(text: text, limit: limit)
                end

                def excerpt(trace:, limit:, fields: Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence::CONTENT_FIELDS, **)
                  return unless public_input?(trace: trace)

                  text = describe(payload: trace[:content_payload], limit: limit, fields: fields)
                  text unless text.empty?
                end

                def private_fields?(payload:, **)
                  Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence::PRIVATE_FIELDS.any? { |key| payload.key?(key) || payload.key?(key.to_s) }
                end

                def public_input?(trace:, **)
                  return false if %w[firmware identity].include?(trace[:trace_type].to_s) || trace[:storage_tier].to_s == 'erased'

                  payload = trace[:content_payload]
                  if payload.is_a?(Hash)
                    return false if payload.key?(:dream_agenda) || payload.key?('dream_agenda')
                    return false if private_fields?(payload: payload)
                    return false if %w[llm dream].include?((payload[:source] || payload['source']).to_s)
                  end
                  Array(trace[:domain_tags]).none? { |tag| tag.to_s.match?(/\A(?:dream:|partner:|owner:|partner_interaction\z)/i) }
                end

                # A recovery can own the selected check without adding an agenda
                # item. Neither agenda order nor a later size filter authorizes
                # replacing that choice with another record's default.
                def review_questions(data:, gaps:, **)
                  return gaps.filter_map { |row| row.dig(:content, :question) } unless data[:workflow_reviews]

                  chosen = data[:workflow_check]
                  return [] unless chosen.is_a?(String)

                  offered = Array(data[:workflow_reviews]).any? do |record|
                    record.is_a?(Hash) && record[:next_checks].is_a?(Hash) && record[:next_checks].value?(chosen)
                  end
                  offered ? [chosen] : []
                end

                def technical_notes(gaps:, **)
                  findings = gaps.filter_map { |row| row[:content] if row.dig(:content, :evidence) }
                  reports, measured = findings.partition do |row|
                    row[:model] == :repository_change && row.dig(:evidence, :verified) != true
                  end
                  [reports, measured].map { |rows| rows.filter_map { |item| item[:description] } }
                end

                def recent_signatures(window:, **)
                  seen = {}
                  window.each_with_index do |entry, index|
                    entry[:signatures].each { |key| seen[key] = (index + 1).fdiv(window.size) }
                  end
                  seen
                end

                def first_omission(backlog:, signatures:, **)
                  backlog.each do |id, row|
                    return id if row && !signatures.include?(row[:signature])
                  end
                  nil
                end

                # A sweep can outlive the prompt window. Compare old receipts
                # with the event time, never with later reinforcement.
                def unreviewed_sources(traces:, signals:, seen:, open_ids:, config:, **)
                  candidates = archive_candidates(traces: traces, signals: signals, seen: seen, open_ids: open_ids, config: config)
                  return traces if candidates.empty?

                  reviewed = yield(candidates.to_set(&:first), candidates.min_by { |row| row[1] }[1])
                  return traces if reviewed.empty?

                  removed = Set.new
                  candidates.each do |digest, at, id, cue|
                    next unless reviewed.key?(digest) && reviewed.fetch(digest) >= at

                    cue ? signals.delete(cue) : removed.add(id)
                  end
                  traces.reject { |trace| removed.include?(trace[:trace_id]) }
                end

                def archive_candidates(traces:, signals:, seen:, open_ids:, config:, **)
                  cues = signals.to_h { |text, (_at, id)| [id, text] }
                  traces.each_with_object([]) do |trace, rows|
                    id = trace[:trace_id]
                    cue = cues[id]
                    text = excerpt(trace: trace, limit: config[:trace_bytes]) if eligible_trace?(trace: trace, open_ids: open_ids)
                    next unless text || cue

                    at = timestamp(trace: trace.slice(:created_at))
                    if text
                      digest = Digest::SHA256.hexdigest(normalize(text: text))
                      rows << [digest, at, id, nil] unless seen.key?(digest)
                    end
                    next unless cue

                    digest = Digest::SHA256.hexdigest(normalize(text: cue))
                    rows << [digest, at, id, cue] unless seen.key?(digest)
                  end
                end

                # Keep the newest copy of each reflection independently of the
                # evidence window. Only complete text can prove an exact repeat,
                # even when the prompt budget later omits it.
                def narration_context(history:, limit:, **)
                  recent = history.reverse_each.lazy.select { |entry| entry[:narrative] }
                                  .uniq { |entry| entry[:narrative] }.first(limit).reverse
                  signatures = recent.filter_map do |entry|
                    Digest::SHA256.hexdigest(entry[:narrative]) unless entry[:excerpt]
                  end
                  [recent.map { |entry| entry[:narrative] }, signatures]
                end

                def admitted_selection(packed:, open_ids:, seen:, history:, signals:, **)
                  admitted = Array(packed[:evidence])
                  selected = admitted.map { |row| row[:trace] }
                  partners = Array(packed[:partner_context])
                  signatures = admitted.map { |row| row[:signature] }
                  signatures.concat(partners.map { |text| Digest::SHA256.hexdigest(normalize(text: text)) }).uniq!
                  new_count = signatures.count { |key| !seen.key?(key) }
                  occurrences = admitted.flat_map do |row|
                    row.fetch(:occurrences).map { |occurrence| occurrence.merge(text: row.dig(:trace, :content_payload)) }
                  end
                  log.debug do
                    prior = history.reverse_each.map { |entry| entry[:narrative] }
                    offsets = Array(packed[:previous_narrations]).map { |text| prior.index(text) + 1 }
                    "action=select_evidence unresolved=#{open_ids.size} admitted=#{selected.size} new=#{new_count} " \
                      "prior_cycles=#{history.size} prior_offsets=#{offsets} partner_cues=#{partners.size}"
                  end
                  {
                    evidence:            selected,
                    source_ids:          occurrences.flat_map { |row| row[:trace_ids] }.uniq | partners.filter_map { |text| signals.fetch(text).last },
                    source_occurrences:  occurrences,
                    unresolved_traces:   selected.select { |trace| open_ids.include?(trace[:trace_id]) },
                    signatures:          signatures,
                    partner_context:     partners,
                    previous_narrations: Array(packed[:previous_narrations]),
                    new_evidence_count:  new_count
                  }
                end

                def group_bytes(key:, **)
                  json_dump({ key => [] }).bytesize - 2
                end

                # The selection pass retains ranking data locally. Only the
                # corresponding observation appears in the serialized prompt.
                def projected_payload(groups:, key:, row:, ranked:, **)
                  value = packed_value(row: row, ranked: ranked && key == :evidence)
                  groups.merge(key => Array(groups[key]) + [value])
                end

                def packed_value(row:, ranked:, **)
                  return row unless ranked

                  value = observation(trace: row.fetch(:trace))
                  row[:source_key] ? value.merge(source_key: row[:source_key]) : value
                end

                def packing_order(groups:, lock_evidence:, **)
                  return [groups] unless lock_evidence

                  primary = groups.slice(:evidence, :partner_context, :workflow_reviews)
                  rest = groups.except(:evidence, :partner_context, :workflow_reviews)
                  return [primary, rest] unless rest.key?(:verified_outcomes)

                  reports, suggestions = Array(rest[:proposed_checks]).partition { |row| measured_check?(row: row) }
                  current = { verified_outcomes: rest.delete(:verified_outcomes), proposed_checks: reports }
                  rest[:proposed_checks] = suggestions
                  [primary, current, rest]
                end

                def measured_check?(row:, **)
                  row[:type] == :architectural_gap && row.dig(:proposal, :evidence)
                end

                def whole_groups(groups:, capacities:, **)
                  groups.each_with_object({}) do |(key, rows), selected|
                    offered = capacities.key?(key) ? rows.first(capacities[key]) : rows
                    selected[key] = offered unless offered.empty?
                  end
                end

                def each_candidate(groups:, packed:, capacities:, **)
                  groups.values.map(&:size).max.to_i.times do |index|
                    groups.each do |key, rows|
                      # Count accepted rows. A large candidate must not use a
                      # slot or hide a smaller record later in the same group.
                      next if capacities.key?(key) && Array(packed[key]).size >= capacities[key]

                      row = rows[key == :previous_narrations ? -index - 1 : index]
                      yield(key, row) if row
                    end
                  end
                end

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
                def select_records(traces:, open_ids:, cues:, seen:, config:, now:, backlog:, **)
                  limit = config[:trace_limit]
                  return [[], false] if limit.zero?

                  ordered = ranked_candidates(traces: traces, open_ids: open_ids, cues: cues, config: config, now: now)
                  chosen = {}
                  occurrences = Hash.new { |index, key| index[key] = [] }
                  encounter = traces.each_with_index.to_h { |trace, index| [trace[:trace_id], index] }
                  excerpts = {}
                  floor = nil
                  oversized = false
                  budget = config[:prompt_bytes]
                  capacity = budget - group_bytes(key: :evidence) - 2 if budget
                  ordered.reverse_each do |bound, trace|
                    break if Legion::Settings[:client][:shutting_down]

                    next unless ranked_or_companion?(trace: trace, bound: bound, floor: floor, backlog: backlog, chosen: chosen, config: config)

                    row = score_candidate(trace: trace, age: -bound[2], cues: cues, seen: seen, config: config, excerpts: excerpts)
                    next unless row

                    unless fits?(row: row, capacity: capacity)
                      oversized = true unless seen.key?(row[:signature])
                      next
                    end

                    id = trace[:trace_id]
                    occurrences[row[:signature]] << source_occurrence(trace: trace)
                    backlog[id] = row if backlog.key?(id) && !seen.key?(row[:signature])
                    floor = retain!(chosen: chosen, row: row, limit: limit, floor: floor)
                  end
                  log.debug { "action=rank_evidence candidates=#{ordered.size} unique=#{chosen.size} limit=#{limit} oversized=#{oversized}" }
                  rows = ranked_batch(chosen: chosen, seen: seen, config: config, backlog: backlog)
                  rows.each do |row|
                    row[:occurrences] = occurrences.fetch(row[:signature]).compact.uniq.sort_by { |item| encounter.fetch(item[:trace_ids].first) }
                  end
                  [rows, oversized]
                end

                def ranked_or_companion?(trace:, bound:, floor:, backlog:, chosen:, config:, **)
                  return true unless backlog.empty? && floor && (bound <=> floor) <= 0

                  companion_candidate?(text: excerpt(trace: trace, limit: config[:trace_bytes]), chosen: chosen)
                end

                # An oversized row must never establish the ranking floor
                # and hide a smaller, lower-ranked observation.
                def fits?(row:, capacity:, **)
                  return true unless capacity

                  row[:bytes] = json_dump(observation(trace: row[:trace]).merge(source_key: 's1')).bytesize
                  row[:bytes] <= capacity
                end

                def ranked_batch(chosen:, seen:, config:, backlog:, **)
                  rows = chosen.values.sort_by { |row| row[:rank] }.reverse
                  # A sweep may outlive the novelty window. Anchor each bounded
                  # page at its oldest eligible observation before ranking the rest.
                  oldest = backlog.each_value.find(&:itself)
                  rows = ([oldest] + rows.reject { |row| row[:signature] == oldest[:signature] }).first(config[:trace_limit]) if oldest
                  return rows unless config[:weights][:novelty].positive?

                  fresh = rows.reject { |row| seen.key?(row[:signature]) }
                  fresh.empty? ? rows : fresh
                end

                def ranked_candidates(traces:, open_ids:, cues:, config:, now:, **)
                  maximum_overlap = 1.0 unless cues.empty?
                  at = now.to_f
                  traces.filter_map do |trace|
                    next unless eligible_trace?(trace: trace, open_ids: open_ids)

                    bound = rank(trace: trace, age: at - timestamp(trace: trace), overlap: maximum_overlap, seen: 0.0, config: config)
                    [bound, trace]
                  end.sort_by!(&:first)
                end

                def eligible_trace?(trace:, open_ids:, **)
                  return true if open_ids.include?(trace[:trace_id])

                  Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence::WORK_TYPES.include?(trace[:trace_type]) &&
                    Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence::LOCAL_ORIGINS.include?(trace[:origin])
                end

                def score_candidate(trace:, age:, cues:, seen:, config:, excerpts:, **)
                  text = excerpt(trace: trace, limit: config[:trace_bytes])
                  return unless text

                  # Cues are constant for this selection. Only reuse text-derived
                  # values after visibility checks, never the rank or trace ID.
                  key = [text.encoding, text]
                  signature, overlap, normalized = excerpts.fetch(key) do
                    normalized = normalize(text: text)
                    match = (terms(text: normalized) & cues).size.fdiv(cues.size) unless cues.empty?
                    excerpts.shift if excerpts.size >= config[:trace_limit]
                    excerpts[key] = [Digest::SHA256.hexdigest(normalized), match, normalized]
                  end
                  score = rank(trace: trace, age: age, overlap: overlap, seen: seen.fetch(signature, 0.0), config: config)
                  sample = trace.slice(:trace_id, :trace_type, :strength, :emotional_valence, :emotional_intensity, :confidence)
                  { rank: score, trace: sample.merge(content_payload: text), signature: signature, normalized: normalized }
                end

                # Once the ranking floor is final, only companions can matter.
                # ASCII candidates can be rejected by an exact literal pattern;
                # Unicode retains the full normalization path.
                def companion_candidate?(text:, chosen:, **)
                  return false unless text
                  return true unless text.ascii_only? && chosen.values.all? { |row| row[:normalized].ascii_only? }

                  chosen.each_value.any? do |row|
                    row[:companion_pattern] ||= Regexp.new("\\A[ \\t\\n\\v\\f\\r]*#{row[:normalized].split.map do |part|
                      Regexp.escape(part)
                    end.join('[ \\t\\n\\v\\f\\r]+')}[ \\t\\n\\v\\f\\r]*\\z", Regexp::IGNORECASE)
                    row[:companion_pattern].match?(text)
                  end
                end

                def retain!(chosen:, row:, limit:, floor:, **)
                  threshold = chosen.dig(row[:signature], :rank) || floor
                  return floor if threshold && (row[:rank] <=> threshold) <= 0

                  chosen[row[:signature]] = row
                  return if chosen.size < limit

                  if chosen.size > limit
                    weakest = chosen.min_by { |_key, item| item[:rank] }
                    chosen.delete(weakest.first)
                  end
                  chosen.values.map { |item| item[:rank] }.min
                end

                def recent_context(traces:, config:, **)
                  return {} if config[:recent_limit].zero?

                  signals = {}
                  traces.each do |trace|
                    payload = trace[:content_payload]
                    unless payload.is_a?(Hash) && Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence::LOCAL_ORIGINS.include?(trace[:origin])
                      next
                    end
                    unless Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence::PARTNER_FIELDS.any? { |key| payload.key?(key) || payload.key?(key.name) }
                      next
                    end

                    text = excerpt(trace: trace, limit: config[:trace_bytes], fields: Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence::PARTNER_FIELDS)
                    next unless text

                    at = timestamp(trace: trace)
                    signals[text] = [at, trace[:trace_id]] if !signals.key?(text) || at > signals[text].first
                  end
                  signals.max_by(config[:recent_limit]) { |text, source| [source.first, text] }.to_h
                end

                def describe(payload:, limit:, fields: Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence::CONTENT_FIELDS, **)
                  return clip(text: payload, limit: limit) if payload.is_a?(String)
                  return '' unless payload.is_a?(Hash)

                  parts = fields.filter_map do |key|
                    text = clip(text: payload[key] || payload[key.to_s], limit: limit)
                    "#{key}: #{text}" unless text.empty?
                  end
                  clip(text: parts.join(' | '), limit: limit)
                end

                def timestamp(trace:, **)
                  [trace[:created_at], trace[:last_reinforced]].filter_map do |time|
                    time.to_time.to_f if time.is_a?(Time) || time.is_a?(DateTime)
                  end.max.to_f
                end

                def normalize(text:, **)
                  return text.downcase(:ascii).tr_s(" \t\n\v\f\r", ' ').strip if text.encoding == Encoding::UTF_8 && text.ascii_only?

                  text.unicode_normalize(:nfkc).downcase(:fold).gsub(/[[:space:]]+/, ' ').strip
                end

                def terms(text:, **)
                  text.scan(/[\p{L}\p{M}\p{N}]+/).uniq
                end

                def rank(trace:, age:, overlap:, seen:, config:, **)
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
