# frozen_string_literal: true

require 'legion/json/helper'
require 'legion/logging/helper'
require 'legion/extensions/agentic/imagination/dream/helpers/evidence'

module Legion
  module Extensions
    module Agentic
      module Imagination
        module Dream
          module Helpers
            # A challenge grades one prediction. A later completion can
            # coexist with a correctly predicted failure on the same route.
            module WorkflowForecast
              extend Legion::Logging::Helper
              extend Legion::JSON::Helper

              class << self
                def select(items:, recoveries:, data:, limit:, technical:, **)
                  checks, other = items.partition do |item|
                    item.dig(:content, :model) == :workflow_execution && linked?(row: item.dig(:content, :evidence))
                  end
                  resolved, ordinary = recoveries.partition { |row| linked?(row: row) }
                  return [items, recoveries] if checks.empty? && resolved.empty?

                  # Keep an independently measured review eligible when a
                  # current observation or queued agenda owns this turn.
                  unless technical && yield
                    log.debug { "action=review_workflow status=pending forecasts=#{checks.size + resolved.size} technical=#{technical}" }
                    return [other, ordinary]
                  end

                  sources = resolved + checks
                  records = sources.each_with_index.filter_map { |item, index| public_measurement(item: item, index: index) }
                  return [other, ordinary] if records.empty?

                  offered = admitted(records: records, limit: limit, alternatives: other.size + ordinary.size)
                  return [other, ordinary] if offered.empty?

                  data[:workflow_reviews] = offered
                  data[:forecast_hypotheses] = offered.filter_map { |record| hypothesis(record: record) }
                  log.debug { "action=review_workflow offered=#{offered.size} pending=#{sources.size - offered.size}" }
                  offered.map { |record| finding(source: sources.fetch(record[:entry] - 1), record: record) }.partition { |row| !row.key?(:recovery_id) }
                end

                def schema(records:, **)
                  choices = records.flat_map { |record| record.fetch(:next_checks).keys }
                  { type: 'object', required: ['check'], additionalProperties: false, properties: { check: { type: 'string', enum: choices } } }
                end

                def complete!(text:, records:, findings:, **)
                  return if text.nil?

                  answer = json_load(text) if text.start_with?('{')
                  if answer.is_a?(Hash) && answer.keys == [:check]
                    choice = answer.fetch(:check)
                    selected = records.find { |record| record[:next_checks].key?(choice) }
                  end
                  unless selected
                    log.warn { 'action=review_workflow status=rejected reason=unsupported_check' }
                    return
                  end

                  question = selected[:next_checks].fetch(choice)
                  # This copy belongs to the draft agenda. Keep the choice
                  # in its semantic trace as well as the journal reflection.
                  item = findings.find { |row| row[:forecast_entry] == selected[:entry] }
                  item[:content][:question] = question if item
                  yield question if block_given?
                  statements = records.map do |row|
                    facts = "#{observation(record: row)} #{comparison(record: row)}"
                    row[:later_completion] ? facts : "#{facts} Recovery still needs confirmation."
                  end
                  log.debug { "action=review_workflow status=accepted check=#{choice} forecasts=#{records.size}" }
                  (statements + ['The cause remains unknown.', question]).join(' ')
                rescue Legion::JSON::ParseError => e
                  handle_exception(e, level: :warn, operation: :review_workflow)
                  nil
                end

                def admitted(records:, limit:, alternatives:, **)
                  budget = Legion::Extensions::Agentic::Imagination.settings[:dream][:context][:prompt_bytes]
                  packed = Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.pack(
                    groups: { workflow_reviews: records }, budget: budget
                  )
                  offered = Array(packed&.dig(:workflow_reviews)).first(limit)
                  if offered.empty?
                    raise ArgumentError, 'dream.context.prompt_bytes cannot fit one workflow review' if alternatives.zero?

                    log.warn { "action=review_workflow status=pending reason=prompt_too_small alternatives=#{alternatives}" }
                  end

                  offered
                end

                def finding(source:, record:, **)
                  description = observation(record: record)
                  return source.merge(description: description) if source.key?(:recovery_id)

                  content = source.fetch(:content).merge(description: description, question: record[:next_checks].values.first)
                  source.merge(content: content, forecast_entry: record[:entry])
                end

                def linked?(row:, **)
                  row.is_a?(Hash) && row.values_at(:proposal_id, :challenge_id, :challenge_outcome, :predicted_outcome, :observed_outcome).any?
                end

                def public_measurement(item:, index:, **)
                  recovered = item.key?(:recovery_id)
                  return if Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.private_fields?(payload: item)
                  return if !recovered && Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.private_fields?(payload: item[:content])

                  measurement(row: recovered ? item : item.dig(:content, :evidence), recovered: recovered, index: index)
                end

                def measurement(row:, recovered:, index:, **)
                  unless valid_receipt?(row: row, recovered: recovered)
                    log.warn { 'action=review_workflow status=rejected reason=invalid_receipt' }
                    return
                  end

                  subject = public_subject(row: row)
                  return unless subject

                  grade = row[:challenge_outcome] if row[:challenge_id] && %w[correct incorrect].include?(row[:challenge_outcome])
                  prediction = row[:predicted_outcome] if row[:challenge_id] && %w[failed success].include?(row[:predicted_outcome])
                  actual = row[:observed_outcome] if grade && prediction && %w[failed success].include?(row[:observed_outcome])
                  if actual && (grade == 'correct') != (prediction == actual)
                    log.warn { 'action=review_workflow status=rejected reason=inconsistent_grade' }
                    return
                  end

                  source = row[:repository] ? :repository : :workflow
                  {
                    entry: index + 1, subject: subject, source: source, failures: row[:failures],
                    predicted_outcome: prediction, observed_outcome: actual, challenge_outcome: grade, later_completion: recovered ? true : nil, cause: nil,
                    next_checks: questions(subject: subject, entry: index + 1, source: source, recovered: recovered)
                  }
                end

                def valid_receipt?(row:, recovered:, **)
                  return false if Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.private_fields?(payload: row)

                  ids = row.values_at(:relationship_id, :synapse_id, :failures, :proposal_id)
                  ids << row[:challenge_id] if row[:challenge_id]
                  ids << row[:recovery_task_id] if recovered
                  return false unless ids.all? { |id| id.is_a?(Integer) && id.positive? }

                  tasks = row[:task_ids]
                  tasks.is_a?(Array) && tasks.size.between?(1, row[:failures]) && tasks.uniq == tasks &&
                    tasks.all? { |id| id.is_a?(Integer) && id.positive? } && !tasks.include?(row[:recovery_task_id])
                end

                def public_subject(row:, **)
                  if row[:repository]
                    repo = row[:repository]
                    return repo if repo.is_a?(String) && repo.match?(%r{\A[\w.-]+/[\w.-]+\z})

                    return
                  end

                  runner, operation = row.values_at(:runner_class, :function)
                  return unless runner.is_a?(String) && runner.match?(/\A[A-Za-z_]\w*(?:::[A-Za-z_]\w*)*\z/)
                  return unless operation.is_a?(String) && operation.match?(/\A[A-Za-z_]\w*[?!]?\z/)

                  "#{runner}##{operation}"
                end

                def questions(subject:, entry:, source:, recovered:, **)
                  if source == :repository
                    repeat = "Do the same required checks pass or fail on the next independent change in #{subject}?"
                    compare = "Which required checks, if any, fail again on a different revision in #{subject}?"
                  elsif recovered
                    repeat = "Does the next independent delivery to #{subject} also complete on this route?"
                    compare = "Did a failed delivery and a completed one to #{subject} use the same inputs on this route?"
                  else
                    repeat = "Does the next independent delivery to #{subject} complete or fail on the same route?"
                    compare = "For matching inputs to #{subject}, do recorded results differ between standalone and routed calls?"
                  end
                  { "repeat_#{entry}" => repeat, "compare_#{entry}" => compare }
                end

                def observation(record:, **)
                  count = record.fetch(:failures)
                  if record[:source] == :repository
                    observed = "I found failed required checks on #{count} #{count == 1 ? 'change' : 'changes'} in #{record[:subject]}."
                    recovery = 'A later change passed the required checks.'
                  else
                    observed = "I found #{count} failed #{count == 1 ? 'delivery' : 'deliveries'} for #{record[:subject]}."
                    recovery = 'A later delivery completed on this route.'
                  end
                  observed += " #{recovery}" if record[:later_completion]
                  if record[:observed_outcome]
                    result = record[:observed_outcome] == 'success' ? 'succeeded' : 'failed'
                    observed += " The independently graded attempt #{result}."
                  end
                  observed
                end

                def hypothesis(record:, **)
                  return unless record[:predicted_outcome]

                  expected = record[:predicted_outcome] == 'success' ? 'success' : 'failure'
                  "The forecast for #{record[:subject]} predicted #{expected}."
                end

                def comparison(record:, **)
                  forecast = { 'failed' => 'failure', 'success' => 'success' }[record[:predicted_outcome]]
                  if record[:observed_outcome]
                    accuracy = record[:challenge_outcome] == 'correct' ? 'correctly' : 'incorrectly'
                    return "The forecast #{accuracy} predicted #{forecast}."
                  end

                  if record[:challenge_outcome]
                    verdict = record[:challenge_outcome] == 'correct' ? 'matched' : 'missed'
                    return "The forecast of #{forecast} #{verdict} its observation. The comparison omits the observed result." if forecast

                    return "The forecast #{verdict} its observation. The comparison omits both values."
                  end

                  expected = forecast ? "The forecast predicts #{forecast}." : 'The forecast value is unavailable.'
                  "#{expected} I need an independent outcome to judge it."
                end
              end
            end
          end
        end
      end
    end
  end
end
