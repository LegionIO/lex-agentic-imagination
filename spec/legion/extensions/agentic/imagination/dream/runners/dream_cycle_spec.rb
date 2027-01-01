# frozen_string_literal: true

require 'timeout'

RSpec.describe Legion::Extensions::Agentic::Imagination::Dream::Runners::DreamCycle, :isolated_dream_journal do
  let(:memory_store)    { Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new }
  let(:memory_client)   { Legion::Extensions::Agentic::Memory::Trace::Client.new(store: memory_store) }
  let(:identity_client) { Legion::Extensions::Agentic::Self::Identity::Client.new }
  let(:emotion_client)  { Legion::Extensions::Agentic::Affect::Emotion::Client.new }
  let(:client) do
    Legion::Extensions::Agentic::Imagination::Dream::Client.new(
      memory:   memory_client,
      identity: identity_client,
      emotion:  emotion_client
    )
  end
  let(:trace_helper) { Legion::Extensions::Agentic::Memory::Trace::Helpers::Trace }

  describe '#execute_dream_cycle' do
    context 'when the job engine tracks this invocation' do
      let(:task) { { task_id: 41, runner_class: described_class.name, function: 'execute_dream_cycle' } }

      before do
        context = stub_const('Legion::Context', Module.new)
        allow(context).to receive_messages(current_task_context: task, current_session: nil)
        allow(described_class).to receive(:memory).and_return(memory_client)
      end

      it 'does not teach the observer that an empty review succeeded' do
        expect(described_class.execute_dream_cycle(task_id: 41)).to include(success: false, status: 'task.skipped', reason: :no_current_observations)
        expect(described_class.execute_dream_cycle(task_id: 42)).to include(success: true, status: :completed)
        expect(described_class.execute_dream_cycle).to include(success: true, status: :completed)
        expect(client.execute_dream_cycle(task_id: 41)).to include(success: true, status: :completed)
        task[:function] = :another_operation
        expect(described_class.execute_dream_cycle(task_id: 41)).to include(status: :completed)
        task.merge!(function: :execute_dream_cycle, runner_class: 'OtherRunner')
        expect(described_class.execute_dream_cycle(task_id: 41)).to include(status: :completed)
      end

      it 'counts a real identity measurement even without a new memory' do
        allow(described_class).to receive(:identity).and_return(identity_client)
        identity_client.observe_behavior(dimension: :vocabulary_patterns, value: 0.5)
        result = described_class.execute_dream_cycle(task_id: 41, identity_observations: { vocabulary_patterns: 0.8 })
        expect(result).to include(success: true, status: :completed)
        expect(identity_client.identity_status).to include(entropy_history_size: 1)
      end

      it 'distinguishes absent optional Memory from an unavailable configured store' do
        allow(described_class).to receive(:memory).and_return(nil, memory_client)
        allow(memory_client).to receive(:store).and_return(nil)
        expect(described_class.execute_dream_cycle(task_id: 41)).to include(status: 'task.skipped', reason: :memory_not_available)
        expect(described_class.execute_dream_cycle(task_id: 41)).to include(success: false, status: :failed, reason: :memory_not_available)
      end

      it 'cancels for shutdown and skips an overlap without entering Memory' do
        expect(memory_client).not_to receive(:store)
        Legion::Settings.with_overlay(client: { shutting_down: true }) do
          expect(described_class.execute_dream_cycle(task_id: 41)).to include(success: false, status: 'task.cancelled', reason: :shutting_down)
        end
        allow(Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamStore).to receive(:admit!).and_return(false)
        expect(described_class.execute_dream_cycle(task_id: 41)).to include(success: false, status: 'task.skipped', reason: :cycle_active)
      end

      it 'distinguishes an invalidated Memory window from an ordinary write error' do
        stale = Class.new(StandardError)
        stub_const('Legion::Extensions::Agentic::Memory::Trace::Helpers::LocalPersistence::StaleWindow', stale)
        allow(memory_store).to receive(:flush).and_raise(stale, 'dream page changed')
        expect(described_class).to receive(:handle_exception).with(an_instance_of(stale), level: :warn, operation: :dream_window)
        expect(described_class.execute_dream_cycle(task_id: 41)).to include(success: false, status: 'task.skipped', reason: :stale_window)
        expect { described_class.execute_dream_cycle }.to raise_error(stale)
        allow(memory_store).to receive(:flush).and_raise(IOError, 'write failed')
        expect { described_class.execute_dream_cycle(task_id: 41) }.to raise_error(IOError, 'write failed')
      end

      it 'distinguishes idle compaction from actual writes, shutdown and invalid replies' do
        allow(described_class).to receive(:select_review!).and_return(:compact)
        service = instance_double(Legion::Extensions::Agentic::Imagination::Dream::Helpers::Compaction, recent: [])
        allow(Legion::Extensions::Agentic::Imagination::Dream::Helpers::Compaction).to receive(:new).and_return(service)
        progress = { batches: 0, inputs: 0, summaries: 0 }
        allow(service).to receive(:run) { progress.dup }
        %i[current busy waiting disabled].each do |status|
          progress[:status] = status
          expect(described_class.execute_dream_cycle(task_id: 41)).to include(success: false, status: 'task.skipped', reason: status)
          expect(described_class.execute_dream_cycle).to include(success: true, status: status)
        end
        progress.merge!(status: :waiting, inputs: 8, summaries: 1, batches: 1)
        expect(described_class.execute_dream_cycle(task_id: 41)).to include(success: true, status: :waiting)
        %i[deferred prompt_too_small].each do |status|
          progress[:status] = status
          expect(described_class.execute_dream_cycle(task_id: 41)).to include(success: false, status: status)
        end
        progress[:status] = :deferred
        progress[:reason] = :shutting_down
        expect(described_class.execute_dream_cycle(task_id: 41)).to include(success: false, status: 'task.cancelled', reason: :shutting_down)
      end
    end

    it 'returns a result hash with all nine phases' do
      result = client.execute_dream_cycle
      expect(result[:phases].keys).to contain_exactly(
        :memory_audit, :association_walk, :contradiction_resolution,
        :identity_entropy_check, :agenda_formation, :consolidation_commit,
        :knowledge_promotion, :dream_reflection, :dream_narration
      )
    end

    it 'records phase outcomes and the cycle duration through a standalone client' do
      events = []
      allow(client.log).to receive(:debug) { |*args, &block| events << (block ? block.call : args.first) }
      result = client.execute_dream_cycle
      expect(result[:status]).to eq(:completed)
      expect(events).to include(a_string_matching(/action=dream_phase phase=memory_audit status=completed elapsed_ms=\d+/))
      expect(events).to include(a_string_matching(/action=execute_dream_cycle elapsed_ms=\d+/))
      expect(events.count { |line| line.include?('action=dream_phase') && line.include?('elapsed_ms=') }).to eq(result[:phases].size)
    end

    it 'returns completed status' do
      result = client.execute_dream_cycle
      expect(result).to include(status: :completed, success: true)
    end

    it 'skips a cycle when the optional Memory client is missing' do
      hide_const('Legion::Extensions::Agentic::Memory::Trace::Client')
      expect(described_class.execute_dream_cycle).to include(status: :skipped, reason: :memory_not_available)
    end

    it 'skips personal stores before loading their traces or sending context to the background journal' do
      store = Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new(partition_id: 'fixture', identity: 'owner-a')
      memory = Legion::Extensions::Agentic::Memory::Trace::Client.new(store: store)
      personal = Legion::Extensions::Agentic::Imagination::Dream::Client.new(memory: memory)
      expect(store).not_to receive(:all_traces)
      expect(Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal).not_to receive(:write_entry)
      expect(personal.execute_dream_cycle).to include(status: :skipped, reason: :personal_store)
    end

    it 'lets the original phase error reach the job runner without executing later phases' do
      error = IOError.new('unavailable')
      allow(client).to receive(:phase_association_walk).and_raise(error)
      expect(client).not_to receive(:phase_consolidation_commit)
      expect(Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal).not_to receive(:write_entry)
      expect { client.execute_dream_cycle }.to(raise_error { |raised| expect(raised).to equal(error) })
    end

    it 'retries unwritten items before compacting the accepted prefix and keeps later additions' do
      %w[first second].each { |topic| client.dream_store.add_agenda_item(type: :curious, content: { topic: topic }, weight: 0.6) }
      allow(memory_store).to receive(:write_trace).and_wrap_original do |write, trace:|
        if trace.dig(:content_payload, :topic) == 'second'
          client.dream_store.add_agenda_item(type: :curious, content: { topic: 'third' }, weight: 0.6)
          next
        end
        write.call(trace: trace)
      end
      expect(client.execute_dream_cycle).to include(success: false, status: :failed, phase: :consolidation_commit)
      expect(client.dream_store.agenda.map { |item| item.dig(:content, :topic) }).to eq(%w[second third])

      allow(memory_store).to receive(:write_trace).and_call_original
      expect(client.execute_dream_cycle).to include(success: true, status: :completed)
      expect(memory_store.all_traces.map { |row| row.dig(:content_payload, :topic) }).to contain_exactly('first', 'second', 'third')
      expect(client.dream_store.agenda).to be_empty
    end

    it 'propagates a cache flush failure and keeps the original agenda until a flush succeeds' do
      cache_class = Class.new(Legion::Extensions::Agentic::Memory::Trace::Helpers::CacheStore) do
        def cache_get(*) = nil
      end
      cache = cache_class.new
      allow(memory_client).to receive(:store).and_return(cache)
      client.dream_store.add_agenda_item(type: :curious, content: { topic: 'pending' }, weight: 0.5)
      failure = IOError.new('flush failed')
      allow(cache).to receive(:flush).and_raise(failure)
      expect { client.execute_dream_cycle }.to(raise_error { |error| expect(error).to equal(failure) })
      expect(client.dream_store.agenda.size).to eq(1)
      expect(Dir.children(Legion::Extensions::Agentic::Imagination.settings[:dream][:journal_directory])).to be_empty

      allow(cache).to receive(:flush).and_return(true)
      expect(client.execute_dream_cycle).to include(success: true, status: :completed)
      expect(cache.count).to eq(1)
      expect(client.dream_store.agenda).to be_empty
    end

    context 'when the local Memory connection is interrupted' do
      let(:trace_rows) { Legion::Data::Model::Local::Memory::Trace.on }
      let(:write_conflict) { Legion::Extensions::Agentic::Memory::Trace::Helpers::LocalPersistence::WriteConflict }

      around do |example|
        raise 'persistence fixture requires an unused local store' if Legion::Data::Local.connected?

        Dir.mktmpdir('dream-memory') do |directory|
          root = Gem.loaded_specs.fetch('lex-agentic-memory').full_gem_path
          Legion::Data::Local.register_migrations(name: :memory, path: File.join(root, 'lib/legion/extensions/agentic/memory/trace/local_migrations'))
          Legion::Settings.with_overlay(data: { log: false, local: { query_log: false } }) do
            Legion::Data::Local.setup(database: File.join(directory, 'memory.sqlite3'))
            example.run
          ensure
            Legion::Data::Local.shutdown
          end
        end
      end

      it 'cold reads derived agenda origin and original roots through the native Memory store' do
        basis = [%w[observation original revision-1]]
        client.dream_store.add_agenda_item(type: :curious, content: { description: 'Check the observation', interpretation: true,
                                                                  source_trace_ids: ['original'], source_paths: [], basis: basis }, weight: 0.6)
        expect(client.phase_consolidation_commit).to include(traces_written: 1)
        restored = Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new.all_traces.first
        expect(restored[:origin]).to eq(:derived_summary)
        expect(restored[:content_payload]).to include(basis: basis, source_trace_ids: ['original'], interpretation: true)
        expect(restored[:content_payload]).not_to have_key(:source_key)
      end

      def interrupt_hosted_flush
        allow(described_class).to receive(:memory).and_return(memory_client)
        allow(Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer).to receive(:available?).and_return(false)
        memory_store.write_trace(trace: trace_helper.new_trace(type: :episodic, content_payload: 'Verify the change', unresolved: true,
                                                               emotional_intensity: 0.8))
        memory_store.flush
        allow(memory_store).to receive(:flush).and_wrap_original do |flush|
          allow(Legion::Data::Local).to receive(:connected?).and_return(false)
          flush.call
        end
        expect { described_class.execute_dream_cycle }.to raise_error(write_conflict)
        allow(Legion::Data::Local).to receive(:connected?).and_return(true)
        allow(memory_store).to receive(:flush).and_call_original
        memory_store.all_traces.find { |row| row[:trace_type] == :semantic }.fetch(:trace_id)
      end

      it 'finishes a hosted flush without replaying its agenda on either of the next two ticks' do
        staged = interrupt_hosted_flush
        expect(trace_rows.count).to eq(1)
        expect(described_class).not_to receive(:phase_agenda_formation)
        expect(described_class.execute_dream_cycle.dig(:phases, :consolidation_commit)).to include(recovered: true, traces_written: 1)
        expect(described_class.execute_dream_cycle[:phases]).to have_key(:compaction)
        expect(trace_rows.where(trace_type: 'semantic').select_map(:trace_id)).to eq([staged])
      end

      it 'defers an overlapping hosted tick without waiting on the database or changing the admitted cycle' do
        interrupt_hosted_flush
        overlap = nil
        allow(memory_store).to receive(:flush).and_wrap_original do |flush|
          overlap = Timeout.timeout(3) { Thread.new { described_class.execute_dream_cycle }.value }
          flush.call
        end
        expect(described_class.execute_dream_cycle).to include(success: true)
        expect(overlap).to include(success: false, status: :deferred, reason: :cycle_active)
        expect(trace_rows.where(trace_type: 'semantic').count).to eq(1)
      end

      it 'discards a retry when its staged trace was forgotten' do
        staged = interrupt_hosted_flush
        memory_store.delete_trace(trace_id: staged)
        expect(memory_store).not_to receive(:flush)
        expect(described_class.execute_dream_cycle).to include(success: false, reason: :stale_agenda)
        expect(memory_store.trace(trace_id: staged)).to be_nil
        expect(trace_rows.count).to eq(1)
      end

      it 'skips a declined retry and still fails a new attempt without a usable store' do
        interrupt_hosted_flush
        context = stub_const('Legion::Context', Module.new)
        task = { task_id: 52, runner_class: described_class.name, function: :execute_dream_cycle }
        allow(context).to receive_messages(current_task_context: task, current_session: nil)
        allow(memory_client).to receive(:store).and_return(nil)

        expect(described_class.execute_dream_cycle(task_id: 52)).to include(status: 'task.skipped', reason: :stale_agenda)
        expect(described_class.execute_dream_cycle(task_id: 52)).to include(status: :failed, reason: :memory_not_available)
        expect(trace_rows.count).to eq(1)
      end

      it 'drops the receipt if the original evidence is forgotten before retry' do
        interrupt_hosted_flush
        source = memory_store.all_traces.find { |row| row[:trace_type] == :episodic }
        memory_store.delete_trace(trace_id: source.fetch(:trace_id))
        expect(memory_store).not_to receive(:flush)
        expect(described_class.execute_dream_cycle).to include(success: false, reason: :stale_agenda)
      end

      it 'discards a retry when the store is replaced even in the same partition' do
        interrupt_hosted_flush
        replacement = Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new(partition_id: memory_store.partition_id)
        allow(memory_client).to receive(:store).and_return(replacement)
        expect(replacement).not_to receive(:flush)
        expect(described_class.execute_dream_cycle).to include(success: false, reason: :stale_agenda)
        expect(trace_rows.count).to eq(1)
      end

      it 'forgets a pending flush when the hosted client name changes, even if the original owner later returns' do
        interrupt_hosted_flush
        expect(memory_store).not_to receive(:flush)
        Legion::Settings.with_overlay(client: { name: 'another-client' }) do
          expect(described_class.execute_dream_cycle).to include(success: false, reason: :stale_agenda)
        end
        expect(described_class).to receive(:phase_memory_audit).and_raise(IOError, 'fresh admission')
        expect { described_class.execute_dream_cycle }.to raise_error(IOError, 'fresh admission')
      end

      it 'does not resume a flush in another host session' do
        context = Module.new
        stub_const('Legion::Context', context)
        allow(context).to receive(:current_session).and_return(Object.new)
        interrupt_hosted_flush
        allow(context).to receive(:current_session).and_return(Object.new)
        expect(memory_store).not_to receive(:flush)
        expect(described_class.execute_dream_cycle).to include(success: false, reason: :stale_agenda)
      end

      it 'expires a pending receipt on the current partition TTL' do
        interrupt_hosted_flush
        expect(memory_store).not_to receive(:flush)
        Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { partition_ttl: 0 } } } }) do
          expect(described_class.execute_dream_cycle).to include(success: false, reason: :stale_agenda)
        end
      end

      it 'reuses a staged UUID only for the unacknowledged item and writes the journal after a successful flush' do
        item = { type: :curious, content: { topic: 'verify' }, weight: 0.5 }
        client.dream_store.add_agenda_item(**item)
        allow(memory_store).to receive(:flush).and_wrap_original do |flush|
          allow(Legion::Data::Local).to receive(:connected?).and_return(false)
          flush.call
        end
        expect { client.execute_dream_cycle }.to raise_error(write_conflict)
        staged = memory_store.all_traces.fetch(0).fetch(:trace_id)
        expect(trace_rows.count).to eq(0)
        expect(client.dream_store.agenda.size).to eq(1)
        expect(Dir.children(Legion::Extensions::Agentic::Imagination.settings[:dream][:journal_directory])).to be_empty

        allow(Legion::Data::Local).to receive(:connected?).and_return(true)
        allow(memory_store).to receive(:flush).and_call_original
        expect(client.execute_dream_cycle).to include(success: true)
        expect(trace_rows.select_map(:trace_id)).to eq([staged])
        expect(client.dream_store.agenda).to be_empty

        client.dream_store.add_agenda_item(**item)
        expect(client.execute_dream_cycle).to include(success: true)
        expect(trace_rows.select_map(:trace_id).uniq.size).to eq(2)
      end
    end

    context 'after the agenda is committed' do
      let(:enhancer) { Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer }
      let(:journal) { Legion::Extensions::Agentic::Imagination::Dream::Helpers::DreamJournal }
      let(:host) { Legion::Settings[:client].merge(shutting_down: false) }
      let(:scope) { journal.scope(partition: memory_store.partition_id) }

      before do
        state = host
        allow(Legion::Settings).to receive(:[]).and_call_original
        allow(Legion::Settings).to receive(:[]).with(:client).and_return(state)
        memory_store.write_trace(trace: trace_helper.new_trace(type: :episodic, content_payload: 'Review the reported change', unresolved: true))
        allow(enhancer).to receive(:available?).and_return(true)
        allow(enhancer).to receive(:synthesize_agenda).and_return([{ type: :curious, content: { description: 'Check the change' }, weight: 0.6 }])
        allow(enhancer).to receive(:narrate_journal).and_return('Review is still pending.')
        allow(journal).to receive(:write_entry).and_call_original
      end

      def verify_checkpoint
        entries = journal.recent(scope: scope, partition: memory_store.partition_id)
        expect(entries.size).to eq(1)
        expect(entries.first[:signatures].size).to eq(1)
        expect(entries.first[:narrative]).to eq('Review is still pending.')
        host[:shutting_down] = false
        fresh = Legion::Extensions::Agentic::Imagination::Dream::Client.new(memory: memory_client)
        Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { compaction: { enabled: false } } } } }) do
          expect(fresh.execute_dream_cycle[:phases]).to have_key(:compaction)
        end
        expect(memory_store.all_traces.count { |row| row[:trace_type] == :semantic }).to eq(1)
        expect(journal).to have_received(:write_entry).once
        expect(enhancer).to have_received(:synthesize_agenda).once
        expect(enhancer).to have_received(:narrate_journal).once
      end

      it 'defers on shutdown during an accepted write but saves the prepared narrative and signatures' do
        allow(memory_store).to receive(:write_trace).and_wrap_original do |write, trace:|
          id = write.call(trace: trace)
          host[:shutting_down] = true
          id
        end
        expect(client).not_to receive(:phase_knowledge_promotion)
        result = client.execute_dream_cycle
        expect(result).to include(success: false, status: :deferred, reason: :shutting_down)
        expect(result[:phases][:consolidation_commit]).to include(traces_written: 1)
        verify_checkpoint
      end

      it 'finishes the local checkpoint when shutdown starts during the store flush' do
        allow(memory_store).to receive(:flush).and_wrap_original do |flush|
          flush.call.tap { host[:shutting_down] = true }
        end
        expect(client).not_to receive(:phase_knowledge_promotion)
        expect(client.execute_dream_cycle).to include(status: :deferred, reason: :shutting_down)
        expect(memory_store).to have_received(:flush).once
        allow(memory_store).to receive(:flush).and_call_original
        verify_checkpoint
      end

      it 'propagates a late failure after checkpointing so a fresh client does not repeat the effects' do
        failure = IOError.new('reflection interrupted')
        expect(client).to receive(:phase_knowledge_promotion).once.and_return(promoted: 1)
        allow(client).to receive(:phase_dream_reflection).and_raise(failure)
        expect(client).not_to receive(:phase_dream_narration)
        expect { client.execute_dream_cycle }.to(raise_error { |raised| expect(raised).to equal(failure) })
        verify_checkpoint
      end

      it 'reports the actual secondary journal failure while preserving the original phase error' do
        failure = Timeout::Error.new('narration interrupted')
        journal_error = IOError.new('checkpoint unavailable')
        allow(client).to receive(:phase_dream_narration).and_raise(failure)
        allow(journal).to receive(:write_entry).and_raise(journal_error)
        expect(client).to receive(:handle_exception).with(equal(journal_error), level: :error, operation: :write_dream_journal)
        expect { client.execute_dream_cycle }.to(raise_error { |raised| expect(raised).to equal(failure) })
        expect(journal).to have_received(:write_entry).once
      end

      it 'propagates a journal failure when there is no earlier failure' do
        failure = Errno::ENOSPC.new
        allow(journal).to receive(:write_entry).and_raise(failure)
        expect { client.execute_dream_cycle }.to(raise_error { |raised| expect(raised).to equal(failure) })
        expect(journal).to have_received(:write_entry).once
        allow(journal).to receive(:write_entry).and_call_original
        expect(client.execute_dream_cycle.dig(:phases, :consolidation_commit)).to include(recovered: true)
        expect(memory_store.all_traces.count { |row| row[:trace_type] == :semantic }).to eq(1)
        expect(enhancer).to have_received(:synthesize_agenda).once
        expect(enhancer).to have_received(:narrate_journal).once
      end
    end
  end

  describe '#phase_memory_audit' do
    before do
      3.times { |i| memory_store.write_trace(trace: trace_helper.new_trace(type: :episodic, content_payload: { i: i })) }
    end

    it 'leaves decay and migration to the scheduled Memory actors' do
      expect(memory_client).not_to receive(:decay_cycle)
      expect(memory_client).not_to receive(:migrate_tier)
      expect(client.phase_memory_audit).to include(maintenance: :background, decayed: 0, pruned: 0, migrated: 0)
    end

    it 'identifies consolidation candidates' do
      t = trace_helper.new_trace(type: :episodic, content_payload: {})
      t[:reinforcement_count] = 10
      t[:strength] = 0.3
      memory_store.write_trace(trace: t)
      client.phase_memory_audit
      expect(memory_store.trace(trace_id: t[:trace_id])[:consolidation_candidate]).to be true
      expect(memory_store).not_to receive(:write_trace)
      expect(client.phase_memory_audit).to include(consolidation_candidates: 1)
    end
  end

  describe '#phase_association_walk' do
    it 'walks a connected observation from the audit even when the most intense observation has no links' do
      isolated = trace_helper.new_trace(type: :episodic, content_payload: 'Isolated event', emotional_intensity: 1.0)
      start = trace_helper.new_trace(type: :episodic, content_payload: 'First event', emotional_intensity: 0.8)
      middle = trace_helper.new_trace(type: :semantic, content_payload: 'Related concept')
      target = trace_helper.new_trace(type: :trust, content_payload: 'Independent confirmation')
      start[:associated_traces] << middle[:trace_id]
      middle[:associated_traces] << target[:trace_id]
      [isolated, start, middle, target].each { |trace| memory_store.write_trace(trace: trace) }

      expect(memory_store).to receive(:all_traces).once.and_call_original
      expect(memory_store).to receive(:walk_associations).once.and_call_original
      data = {}
      client.phase_memory_audit(data: data)
      expect(data[:evidence].map { |row| row[:trace_id] }).to contain_exactly(isolated[:trace_id], start[:trace_id])
      result = client.phase_association_walk(data: data)
      path = [start, middle, target].map { |trace| trace[:trace_id] }
      expect(result[:start_trace]).to eq(start[:trace_id])
      expect(result[:walk_results]).to contain_exactly(hash_including(path: path, depth: 2))
      expect(client.dream_store.walk_results).to contain_exactly(hash_including(source_id: start[:trace_id], path: path))
      path.each_cons(2) { |from, to| expect(memory_store.associations.dig(from, to)).to eq(1) }
      expect(memory_store.associations).not_to have_key(isolated[:trace_id])
    end

    it 'does not rescan or walk outside an empty audit batch' do
      memory_store.write_trace(trace: trace_helper.new_trace(type: :episodic, content_payload: {}, unresolved: true))
      expect(memory_store).to receive(:all_traces).once.and_call_original
      expect(memory_store).not_to receive(:walk_associations)
      data = {}
      client.phase_memory_audit(data: data)
      expect(data[:evidence]).to be_empty
      expect(client.phase_association_walk(data: data)).to eq(walk_results: [], start_trace: nil)
    end

    it 'returns empty when no unresolved traces' do
      memory_store.write_trace(trace: trace_helper.new_trace(type: :episodic, content_payload: {}))
      result = client.phase_association_walk
      expect(result[:walk_results]).to be_empty
    end
  end

  describe '#phase_contradiction_resolution' do
    it 'detects and resolves contradictions' do
      t1 = trace_helper.new_trace(type: :trust, content_payload: {},
                                  domain_tags: ['reliability'], emotional_valence: 0.8, emotional_intensity: 0.9)
      t2 = trace_helper.new_trace(type: :trust, content_payload: {},
                                  domain_tags: ['reliability'], emotional_valence: -0.7, emotional_intensity: 0.2)
      t2[:last_reinforced] = Time.now.utc - 86_400
      memory_store.write_trace(trace: t1)
      memory_store.write_trace(trace: t2)
      result = client.phase_contradiction_resolution
      expect(result[:detected]).to be >= 1
    end
  end

  describe '#phase_identity_entropy_check' do
    it 'retains the assessment fields but records no neutral samples for missing measurements' do
      result = client.phase_identity_entropy_check
      expect(result).to include(status: :skipped, meaningful: false, reason: :no_observations, entropy: nil, classification: nil, trend: nil)
      expect(identity_client.identity_status[:entropy_history_size]).to eq(0)
      expect(client.dream_store.entropy_history).to be_empty
    end

    it 'keeps unmeasured dimensions, invalid scores and work traces out of identity history' do
      expect(identity_client).not_to receive(:check_entropy)
      expect(client.phase_identity_entropy_check(observations: { temporal_patterns: 0.6 })).to include(reason: :no_baseline)
      expect(client.phase_identity_entropy_check(observations: { unsupported: 0.2, temporal_patterns: Float::NAN }))
        .to include(reason: :no_observations)
      memory_store.write_trace(trace: trace_helper.new_trace(type: :episodic, content_payload: { outcome: 'A fresh startup failed' }))
      expect(client.execute_dream_cycle.dig(:phases, :identity_entropy_check)).to include(status: :skipped, reason: :no_observations)
      directory = Legion::Extensions::Agentic::Imagination.settings[:dream][:journal_directory]
      expect(File.read(Dir.glob(File.join(directory, 'dream-*.md')).fetch(0))).to include('Skipped (no_observations).')
    end

    it 'checks explicit local measurements against recorded dimensions only, without observing them twice' do
      identity_client.observe_behavior(dimension: :vocabulary_patterns, value: 0.5)
      expect(identity_client).to receive(:check_entropy).with(observations: { vocabulary_patterns: 0.8 }).once.and_call_original
      explicit = { vocabulary_patterns: 0.8, temporal_patterns: 0.6, emotional_response: -1, unrelated: 0.7 }.freeze
      result = client.execute_dream_cycle(identity_observations: explicit)
      expect(result.dig(:phases, :identity_entropy_check)).to include(entropy: a_value_between(0, 1), classification: :normal, trend: :stable)
      expect(identity_client.identity_status).to include(observation_count: 1, entropy_history_size: 1)
    end
  end

  describe '#phase_agenda_formation' do
    it 'builds agenda from collected phase data' do
      t = trace_helper.new_trace(type: :episodic, content_payload: {}, unresolved: true, emotional_intensity: 0.7)
      memory_store.write_trace(trace: t)
      client.phase_memory_audit
      client.phase_association_walk
      client.phase_contradiction_resolution
      client.phase_identity_entropy_check
      result = client.phase_agenda_formation
      expect(result).to have_key(:agenda_items)
    end
  end

  describe '#phase_agenda_formation mind_growth integration' do
    before do
      client.phase_memory_audit
    end

    context 'when MindGrowth is available and returns gap items' do
      let(:gap_items) do
        [{ type: :architectural_gap, content: { gap_name: :memory, model: :target_distribution, coverage: 0.03 }, weight: 0.7 }]
      end

      before do
        stub_const('Legion::Extensions::MindGrowth::Runners::DreamIdeation', Class.new)
        allow(Legion::Extensions::MindGrowth::Runners::DreamIdeation)
          .to receive(:dream_agenda_items)
          .and_return({ success: true, items: gap_items, count: 1 })
      end

      it 'preserves the type and evidence from Mind Growth through consolidation' do
        result = client.phase_agenda_formation
        expect(result[:agenda_items]).to eq(1)
        expect(client.dream_store.agenda.first).to include(gap_items.first)
        expect(client.phase_consolidation_commit).to include(traces_written: 1)
        trace = memory_store.all_traces.find { |item| item.dig(:content_payload, :dream_agenda) == :architectural_gap }
        expect(trace.fetch(:content_payload)).to include(gap_items.first[:content])
      end

      it 'fills only spare agenda slots with the highest-weight gaps' do
        limit = Legion::Extensions::Agentic::Imagination.settings[:dream][:agenda_max_items]
        original = Array.new(limit - 1) { |i| { type: :curious, content: { description: "question #{i}" }, weight: 0.3 } }
        allow(Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer).to receive(:available?).and_return(true)
        allow(Legion::Extensions::Agentic::Imagination::Dream::Helpers::LlmEnhancer)
          .to receive(:synthesize_agenda).and_return(original.freeze)
        gap_items << gap_items.first.merge(weight: 1.0, content: { gap_name: :reasoning, model: :target_distribution, coverage: 0.0 })
        gap_items << gap_items.first.merge(weight: 0.1)

        expect(client.phase_agenda_formation).to eq(agenda_items: limit)
        expect(client.dream_store.agenda.map { |item| item[:content] }).to eq(original.map { |item| item[:content] } + [gap_items[1][:content]])
      end

      it 'keeps a full agenda intact without running gap analysis' do
        limit = Legion::Extensions::Agentic::Imagination.settings[:dream][:agenda_max_items]
        limit.times { |index| client.dream_store.add_agenda_item(type: :curious, content: { index: index }, weight: 0.5) }
        before = client.dream_store.agenda.dup

        expect(client.phase_agenda_formation).to eq(agenda_items: limit)
        expect(client.dream_store.agenda).to eq(before)
        expect(Legion::Extensions::MindGrowth::Runners::DreamIdeation).not_to have_received(:dream_agenda_items)
      end

      it 'calls dream_agenda_items on DreamIdeation' do
        client.phase_agenda_formation
        expect(Legion::Extensions::MindGrowth::Runners::DreamIdeation).to have_received(:dream_agenda_items)
      end
    end

    context 'when MindGrowth is not defined' do
      it 'builds agenda without error' do
        result = client.phase_agenda_formation
        expect(result).to have_key(:agenda_items)
      end
    end

    context 'when MindGrowth raises an error' do
      before do
        stub_const('Legion::Extensions::MindGrowth::Runners::DreamIdeation', Class.new)
        allow(Legion::Extensions::MindGrowth::Runners::DreamIdeation)
          .to receive(:dream_agenda_items)
          .and_raise(StandardError, 'connection refused')
      end

      it 'rescues the error and agenda formation continues' do
        result = client.phase_agenda_formation
        expect(result).to have_key(:agenda_items)
      end
    end
  end

  describe '#phase_consolidation_commit' do
    it 'writes to the supplied partition instead of the default store' do
      other = Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new(partition_id: 'other')
      client.dream_store.add_agenda_item(type: :curious, content: { path: %w[a b] }, weight: 0.8)
      expect(client.phase_consolidation_commit(store: other)).to include(traces_written: 1)
      expect(other.all_traces.first[:partition_id]).to eq('other')
      expect(memory_store.count).to eq(0)
    end

    it 'does not count a rejected trace or discard the pending observation' do
      client.dream_store.add_agenda_item(type: :curious, content: {}, weight: 0.8)
      allow(memory_store).to receive(:write_trace).and_return(nil)
      expect(client.phase_consolidation_commit).to include(traces_written: 0, dream_store_cleared: false, error: :trace_write_failed)
      expect(client.dream_store.agenda.size).to eq(1)
    end

    it 'leaves unresolved traces pending when agenda generation is disabled' do
      trace = trace_helper.new_trace(type: :episodic, content_payload: {}, unresolved: true)
      memory_store.write_trace(trace: trace)
      Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { agenda_max_items: 0 } } } }) do
        result = client.execute_dream_cycle
        expect(result[:phases][:consolidation_commit][:traces_written]).to eq(0)
      end
      expect(memory_store.trace(trace_id: trace[:trace_id])[:unresolved]).to be(true)
    end

    it 'writes agenda traces to memory and clears dream store' do
      client.dream_store.add_agenda_item(type: :curious, content: { path: %w[a b] }, weight: 0.8)
      result = client.phase_consolidation_commit
      expect(result[:traces_written]).to eq(1)
      expect(result[:dream_store_cleared]).to be true
    end
  end

  describe '#phase_knowledge_promotion' do
    it 'publishes the existing live association once and refuses its changed original revision' do
      knowledge = Module.new
      stub_const('Legion::Extensions::Apollo::Runners::Knowledge', knowledge)
      traces = %w[first second].map do |text|
        trace_helper.new_trace(type: :episodic, content_payload: { text: text, basis: [['observation', text, 'revision-1']] })
      end
      traces.first[:associated_traces] << traces.last[:trace_id]
      traces.each { |trace| memory_store.write_trace(trace: trace) }
      ids = traces.map { |trace| trace[:trace_id] }
      sources = traces.map do |trace|
        { field: :observations, text: "text: #{trace.dig(:content_payload, :text)}", trace_ids: [trace[:trace_id]], basis: trace.dig(:content_payload, :basis) }
      end
      expect(knowledge).to receive(:handle_ingest).once.with(hash_including(
                                                               content_type: :association,
                                                               context:      hash_including(interpretation: true, source_trace_ids: ids, source_paths: [ids],
                                                                                            basis: sources.flat_map { |row|
                                                                                              row[:basis]
                                                                                            })
                                                             )).and_return(success: true, entry_id: 3)
      data = { walk_results: [{ path: ids, novelty_score: 0.95, source_occurrences: sources }] }
      expect(client.phase_knowledge_promotion(data: data)).to eq(promoted: 1)
      memory_store.write_trace(trace: traces.first.merge(content_payload: { text: 'first', basis: [%w[observation first revision-2]] }))
      expect(client.phase_knowledge_promotion(data: data)).to eq(promoted: 0)
    end

    it 'does not publish a truncated or newly restricted association' do
      knowledge = Module.new
      stub_const('Legion::Extensions::Apollo::Runners::Knowledge', knowledge)
      expect(knowledge).not_to receive(:handle_ingest)
      start = trace_helper.new_trace(type: :episodic, content_payload: 'Observation')
      middle = trace_helper.new_trace(type: :semantic, content_payload: 'Connection')
      target = trace_helper.new_trace(type: :trust, content_payload: 'Other source')
      start[:associated_traces] << middle[:trace_id]
      middle[:associated_traces] << target[:trace_id]
      [start, middle, target].each { |trace| memory_store.write_trace(trace: trace) }
      path = [start, middle, target].map { |trace| trace[:trace_id] }
      sources = [start, middle, target].map { |trace| Legion::Extensions::Agentic::Imagination::Dream::Helpers::Evidence.source_occurrence(trace: trace) }
      data = { walk_results: [{ path: path, novelty_score: 0.95, source_occurrences: sources }] }

      memory_store.write_trace(trace: middle.merge(associated_traces: []))
      expect(client.phase_knowledge_promotion(data: data)).to eq(promoted: 0)
      memory_store.write_trace(trace: middle.merge(content_payload: { owner_id: 'reader', text: 'restricted' }))
      expect(client.phase_knowledge_promotion(data: data)).to eq(promoted: 0)
      memory_store.delete_trace(trace_id: middle[:trace_id])
      expect(client.phase_knowledge_promotion(data: data)).to eq(promoted: 0)
    end

    it 'counts only successful writes through the optional Apollo runner' do
      knowledge = Module.new
      stub_const('Legion::Extensions::Apollo::Runners::Knowledge', knowledge)
      allow(knowledge).to receive(:handle_ingest).and_return(
        { success: false, error: 'apollo_data_not_available' }, { success: true }, { success: true, entry_id: 3 }
      )
      traces = %w[first second].map do |text|
        trace_helper.new_trace(type: :trust, content_payload: { text: text, basis: [['observation', text, 'revision-1']] })
      end
      traces.each { |trace| memory_store.write_trace(trace: trace) }
      sources = traces.map do |trace|
        { field: :observations, text: "text: #{trace.dig(:content_payload, :text)}", trace_ids: [trace[:trace_id]], basis: trace.dig(:content_payload, :basis) }
      end
      data = { contradictions: %w[one two three].map do |reasoning|
        { resolution: :resolved, reasoning: reasoning, trace_ids: traces.map { |trace| trace[:trace_id] }, source_occurrences: sources }
      end }
      expect(client.phase_knowledge_promotion(data: data)).to eq(promoted: 1)
      expect(knowledge).to have_received(:handle_ingest).with(hash_including(content_type: :concept,
                                                                             content:      a_string_starting_with('Contradiction interpretation:'),
                                                                             context:      hash_including(interpretation: true, basis: sources.flat_map { |row|
                                                                               row[:basis]
                                                                             }))).exactly(3).times
      memory_store.write_trace(trace: traces.first.merge(content_payload: { text: 'changed', basis: [%w[observation first revision-2]] }))
      expect(client.phase_knowledge_promotion(data: data)).to eq(promoted: 0)
      memory_store.write_trace(trace: traces.first.merge(content_payload: traces.first[:content_payload].merge(owner_id: 'reader')))
      expect(client.phase_knowledge_promotion(data: data)).to eq(promoted: 0)
      memory_store.write_trace(trace: traces.first)
      memory_store.delete_trace(trace_id: traces.last[:trace_id])
      expect(client.phase_knowledge_promotion(data: data)).to eq(promoted: 0)
    end
  end
end
