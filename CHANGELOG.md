# Changelog

## [Unreleased]

## [0.1.39] - 2027-01-01

### Changed
- Use the published governed `Legion::LLM.chat` entry point for dream reasoning and narration, allowing normal registered tool discovery and completed tool rounds. Keep tool results as reasoning context without granting them original observation lineage.
- Qualify the dependency minimum against published `legion-llm` 0.16.41 and test against the published core and Language 0.1.63 gems.

## [0.1.38] - 2026-12-31

### Fixed
- Preserve individual public source occurrences before evidence text deduplication, including original revisions and flush receipts. Resolve agenda citations only against the exact bounded request, without sending roots or association paths to the model.
- Store dream proposals as derived interpretations and retain only complete locally matched paths. Revalidate original public sources before Apollo promotion; generated contradiction reasoning is a concept interpretation rather than a fact.
- Qualify the native Memory reader against published Memory 0.2.27 and persistence fixtures against published Data 1.11.26. Remove obsolete Data94 source pins while retaining the other approved consumer inputs and explicit publication/deployment limits.

## [0.1.37] - 2026-12-31

### Fixed
- Keep runner implementation with domain Helpers while preserving operation names, client state, Dream phase outcomes and local timer policy. Remove explicit private visibility and accept extra keyword context without removing positional compatibility.
- Restore the default Liminal engine, expose the actual injected Lucidity engine and correct existing cross-module calls to their real recipients. Forecast handoff requires explicit measurements instead of inventing missing values.
- Return typed failures for invalid Imagery mode or risk without writing simulation history. Keep existing valid simulation results.
- Make mutation completions visible at info and validation/storage failures visible through native warning/error handling. Retain debug detail and canonical model-call events without logging prompt text in operation summaries.
- Re-enable runner-return and actor-interval lint checks, remove redundant actor test stubs, and use gem-rooted requires and full owned constant paths. Persistence regressions use the native Data lifecycle and named model without passing database handles.

## [0.1.36] - 2026-12-31

### Fixed
- Defer an explicitly supplied nil, blank or malformed prepared reflection before requesting narration or a replacement. Keep the normal journal request when the reflection is omitted and preserve bounded recovery for completed prose rejected by screening.
- Exercise the real Narrator client, journal and Memory through the prepared-reply consumer in the full suite. Declare its test dependency and qualify CI/security against the corrected Language producer and its paired inputs.

## [0.1.35] - 2026-12-31

### Fixed
- Recover the exact completed compaction claim before selecting new backlog or applying changed input and batch limits. Recheck current sources and summary limits, preserve accepted correction prefixes, and leave new notes for later work without redispatching the completed request.
- Retain an earlier completed answer when its original clipped input cannot be verified, instead of discarding it and authorizing another request.

## [0.1.34] - 2026-12-31

### Fixed
- Resolve bundled runner helpers through their full namespaces and declare maintenance execution flags with the native actor DSL. Preserve existing intervals, task behavior, and local dispatch.
- Release the compaction file lock before inference and live-source reads. Keep an inspectable in-flight claim in the existing receipt, recover completed summaries without another request after a write failure, and withhold automatic retries when dispatch is uncertain.
- Compile the development SQLite dependency against the Ruby 4.1 preview ABI so the complete suite does not load an incompatible precompiled native extension.

## [0.1.33] - 2026-12-24

### Fixed
- Carry the selected workflow check through Language and Self reflection. Keep the question attached to its original finding and allow a recovery to supply the check without creating another agenda item.

## [0.1.32] - 2026-12-24

### Fixed
- Keep an existing recovery acknowledgment across upgrades. Mark new workflow reviews so a genuinely later, independently verified result can update a pending grade once.
- Reserve complete technical findings and recoveries within the configured prompt budget. Hold omitted receipts for later review and surface a budget error before an empty technical request can reach a model.

## [0.1.31] - 2026-12-24

### Fixed
- Keep workflow predictions, measured results, forecast accuracy and later completions distinct in public dreams. Record unknowns explicitly and use the model to choose a future check from the available evidence.
- Preserve pending checks across rejected replies, restarts and prompt limits. Admit a newly verified result for an earlier recovery once. Treat unverified issue reports as hypotheses.

## [0.1.30] - 2026-12-24

### Fixed
- Measure the selected dream payload with the active JSON serializer when it adds indentation. Keep complete observations within the byte limit and resume omitted evidence on the next page. Preserve existing journal keys and the caller's row budget.

## [0.1.29] - 2026-12-24

### Fixed
- Recheck each agenda note and journal reflection after inference. A changed, erased, reassigned or newly withheld source leaves its batch pending. Reinforcing an unchanged note still allows the summary to commit.
- When a reply exceeds the configured summary count, spend the existing correction attempt on a smaller chronological group when possible. Only accepted inputs advance the checkpoint.

## [0.1.28] - 2026-12-24

### Fixed
- Keep an accepted repository comparison from triggering a second, generic question when a supporting source loses eligibility. Preserve the first comparison after a generic review, new comparison evidence and genuine changes to the original history.

## [0.1.27] - 2026-12-24

### Fixed
- Reconsider questions passed over by a successful compaction when the source or prompt limit increases. Keep the earlier checkpoint, recheck the original question in Memory and commit it only once. A failed reply, a stale source or an interrupted write cannot claim that question.

## [0.1.26] - 2026-12-24

### Fixed
- Report handled Aurora and Origami errors through the native exception helper. Reject invalid Aurora events consistently with debug logging on or off. Allow engine programming errors to reach the caller.

## [0.1.25] - 2026-12-24

### Fixed
- Read the six remaining local timer intervals from Legion Settings. Preserve all nine existing cadences and reject nonpositive or nonfinite values before scheduling a timer.

## [0.1.24] - 2026-12-24

### Fixed
- Keep accepted checks when Language rejects a completed reflection. Rebuild only the reflection from screened evidence and prior narration. Exclude rejected model proposals before they reach Memory.
- Let a rejected, completed summary use a remaining compaction slot to rewrite the same notes. Report format, count, byte or screening failures without moving the checkpoint. Set `dream.recover_rejected_reply` to `false` to disable both recovery paths.

## [0.1.23] - 2026-12-23

### Fixed
- Give the complete question priority in each journal entry. Bound each agenda item's display with `dream.journal_item_bytes` (16,384 by default).
- Carry a screened question and its observation into compaction as one note. If only the question fits, keep it intact. Report questions retained in Memory because of input limits and allow later notes to progress.

## [0.1.22] - 2026-12-23

### Fixed
- Finish reviewing a backlog that spans more cycles than the prompt history. Check earlier journal headers for matching observations, work cues and measured outcomes. A later occurrence of the same text stays eligible after the selection window.
- Resume unscoped legacy note compaction when the same verified process identity switches between agent and infra modes. Keep each mode's own agenda and journal checkpoints independent.

## [0.1.21] - 2026-12-23

### Fixed
- Report idle, overlapping and stale dream jobs as `task.skipped` and interrupted jobs as `task.cancelled`. Neither teaches the observer a false success or failure. Standalone clients keep their original results.
- Preserve completed compaction batches and measured reviews as real work. A failed provider, an invalid response or a write error remains visible to the job engine.

## [0.1.20] - 2026-12-23

### Fixed
- Give Self and Language the current observations, outcomes and proposed checks. Save the reflection and narration phases in the dream journal. Reject unusable prepared prose before committing evidence or Memory changes.
- Keep earlier proposals separate from fresh evidence across restarts. Only scoped proposal text can guide a later agenda. A repeated narration contributes a notice and advances the current evidence without recycling the repeated text.
- Limit each cycle to distinct public contradiction pairs. Stop after the configured count and recheck the shutdown state before applying a model verdict.
- Use independent atomic admission for the scheduled runner and each standalone client. A second invocation can defer immediately while the first is waiting for inference.
- Keep runner mixins compatible with hosts that do not call the standalone client constructor. Respect the existing Defense policy for historical generated text while retaining evidence checkpoints.
- Skip the identity check without a measured baseline and current observations. A scheduled public dream no longer appends a synthetic neutral sample to the partner's entropy history.

### Changed
- Request a combined agenda and reflection by default. A completed agenda without a reflection still uses the separate journal request. The normal Legion LLM helper continues to select the route.
- Reserve space for new measured Mind Growth findings and review changed technical evidence before compacting old work. A proposal cannot count as a successful check.
- Review the first verified recovery of a failed operation once, without creating another task. An empty store with no technical findings produces no model calls or journal file.
- Use Memory 0.2.8's rotating local view when available. Commit the selected sources with the window, keep the cursor on failed attempts and compact agenda history chronologically across page boundaries.
- Include the oldest eligible observation in each rotating page and resume at the first omitted observation. A short history or tightly packed prompt cannot permanently displace the rest of a page.

## [0.1.19] - 2026-12-22

### Fixed
- Prefer a connected start from the current dream evidence so an isolated, higher-intensity observation cannot starve the association walk. Skip restricted paths and recheck links before promoting an association to Apollo.

### Added
- Emit one native `log.unknown` marker immediately before each contradiction, agenda, journal or compaction chat. Include the operation, input and system byte counts, and relevant trace IDs or context counts. Skipped operations emit no marker.
- Trace actor selection and direct runner results with lazy debug logging. Dream selection reports the candidate pool, admitted categories and prior cycle offsets.
- Record model input and response sizes, phase and model durations, agenda decisions, journal writes and compaction progress. Report failed or deferred work without advancing its checkpoint.

## [0.1.18] - 2026-12-22

### Fixed
- Disable MCP tool discovery by default on the Imagination extension. Hosts that inherit the parent policy apply it to nested runners while keeping scheduled jobs and local clients available.
- Read compacted questions, checks and conflicts with any spacing around the first pipe. Preserve existing files and apply the summary byte limit before and after formatting new lines.
- Count distinct summaries in each batch and in the recent context shared by the agenda and journal. Repeated lines leave room for other checks.
- Keep distinct prior reflections in chronological order. Record an exact repeat as a journal notice while retaining the new evidence and its signatures. Exclude the notice from later prompts and compaction.
- Accept model text only from completed assistant turns without tool calls. Defer incomplete agendas, journal entries and compaction batches so a partial reply cannot advance the checkpoint.

## [0.1.17] - 2026-12-21

### Fixed
- Dispatch scheduled dreams through the job engine with task tracking and no downstream relationship checks. Propagate the original inference, journal and compaction errors to the runner.
- Prepare the requested journal reflection before writing agenda traces. Keep unacknowledged items eligible for retry, use the selected Memory partition, and record committed evidence even when shutdown interrupts a later phase.
- Defer overlapping cycles and resume unacknowledged SQLite flushes on the same client or hosted runner. Recover the original trace IDs and evidence signatures in process. Discard the receipt when the scope changes or a trace is forgotten.
- Fit whole observations and cues into 860,000 bytes of JSON by default. Record signatures only for admitted data. With novelty enabled, leave reviewed observations out of the next fresh batch.
- Skip empty reflections when counting a compaction batch. Keep the checkpoint before a failed read and report oversized pending notes even when the final group is small.
- Enforce the configured simulation limit across concurrent requests. Preserve pending and running simulations when no slot is available.

### Dependencies
- Require `legion-llm` 0.16.61 or later for the native `Legion::LLM::Helper#llm_chat` interface. The host selects the model and provider for every dream request.
- Dream cycles require `lex-agentic-memory` 0.2.5 or later to detect a lost local connection during a flush.

## [0.1.16] - 2026-12-21

### Changed
- Limit the output reservation for agendas and journal reflections to 32,768 tokens by default. Respect lower host limits and keep the selected input and normal Legion LLM routing intact.
- Leave decay and tier migration to Memory's actors. Rank by the best possible score before processing full text, and skip new inference when the host is shutting down.
- Reuse the signature and relevance of repeated public excerpts within one dream selection. Preserve the ranking of individual traces and compatibility with existing journal signatures.
- Reuse scoped narrations after a verified agent/infra mode change on the same host and Memory partition. Keep compaction checkpoints separate.
- Send complete selected evidence and scoped reflections through normal Legion LLM chat. Use up to 64 memories, 16 work cues and 12 prior narrations per dream by default.
- Compare both observations using the same public fields as the agenda. Read scoped journals even after the operator lowers the selection count.
- Defer a dream when the requested agenda gets no reply. Keep evidence eligible for the next cycle without writing duplicate agenda traces.
- Read compaction sources independently of the journal excerpt limit. Keep eight sources per batch and two batches per cycle. Allow 4096 bytes per summary line and use the standard output token allowance by default. Explicit byte and token settings still apply.

## [0.1.15] - 2026-12-21

### Changed
- Recognize weighted agenda lines returned without the optional item prefix or first separator. Reject unrelated lines and retain the Mind Growth category boundary.
- Rank dream evidence by relevance, recency and recent use. Carry recent scoped narrations, work cues and proposed checks into the prompts. Exclude generated agendas from fresh evidence and preserve open issues.
- Compact prior dream notes incrementally with configurable batch, cycle, summary, token and byte limits. Resume from the last completed journal batch without adding new agenda traces.

## [0.1.14] - 2026-12-20

### Fixed
- Accept Mind Growth's `architectural_gap` items, fill open agenda slots by weight and preserve the dream's own items. Report the actual retained count and keep architecture findings distinct from model-generated items.
- Route dream agenda formation, contradiction resolution and journal narration through the standard Legion LLM chat call. Report provider failures through the logging helper and retain the mechanical agenda fallback.
- Let simulation maintenance prune the oldest terminal simulation and return a count without discarding pending work.
- Align `Legion::Extensions::Agentic::Imagination::TimeTravel::Runners::MentalTimeTravel` with its filename so the host discovers its maintenance timer.
- Keep each scheduled dream's phase results separate. Report runtime failures through the native logging helper and propagate programming errors. Count only accepted Memory writes and confirmed Apollo promotions.

### Changed
- Read dream defaults from `extensions.agentic.imagination.dream` at execution time, including the agenda limit and journal directory. Direct clients use the same settings as the host.
- Pass named arguments to the agenda, contradiction and journal helpers. Use Memory's public client and keyword trace APIs for both injected stores and scheduled cycles.
- Read simulation and journey limits, scoring, vividness, decay and timer intervals from `extensions.agentic.imagination`. A full engine rejects new simulations when every slot is active. Explicit zero limits and `constructed: false` are respected.
- Configure dream selection, association and contradiction weights and promotion thresholds. The audit compares strength against the active Memory profile's episodic starting strength.

### Dependencies
- Require `legion-logging` 1.5.0 or later for structured exception reporting and `legion-settings` 1.4.5 or later for native extension defaults.
- Dream cycles use the optional `lex-agentic-memory` 0.2.4 or later. Tests use the consolidated Self and Affect clients.

## [0.1.13]

### Fixed
- update dream cycle and client to use consolidated Agentic namespace paths instead of stale pre-consolidation references

## [0.1.12] - 2026-03-30

### Changed
- update to rubocop-legion 0.1.7, resolve all offenses

## [0.1.11] - 2026-03-26

### Changed
- fix remote_invocable? to use class method for local dispatch

## [0.1.10] - 2026-03-26

### Changed
- Migrate all memory references from `lex-memory` to `lex-agentic-memory` namespace
- Update gemspec dev dependency from `lex-memory` to `lex-agentic-memory`
- Dream cycle, client, and agenda helpers now use `Agentic::Memory::Trace` namespace

## [0.1.9] - 2026-03-25

### Added
- Cross-module integration helper (`Helpers::CrossModule`) with pipeline mapping: creativity→genesis, genesis→greenhouse, greenhouse→garden, volcano→aurora, imagery→prospection
- Historical calibration for imagery simulation: `estimate_success_likelihood` now uses `simulation_store.simulation_accuracy` as base instead of hardcoded 0.5
- 7 new actors: creativity/maintenance, embodied_simulation/maintenance, time_travel/maintenance, aurora/decay, greenhouse/maintenance, alchemy/decay, mental_simulation/maintenance
- `Alchemy::Runners::CognitiveAlchemy#decay_all` method for periodic substance decay
- Specs for all new actors and cross-module integration

### Fixed
- Cross-module spec uses `hide_const` for proper guard-path testing

## [0.1.8] - 2026-03-24

### Fixed
- Remove redundant parentheses around beginless ranges in alchemy, constellation, and garden constants (rubocop Style/RedundantParentheses)

## [0.1.7] - 2026-03-24

### Added
- Mind Growth integration in `phase_agenda_formation`: calls `MindGrowth::Runners::DreamIdeation.dream_agenda_items` when available and injects architectural gap items into the dream agenda
- `mind_growth_available?` private guard method using `defined?()` for safe optional dependency check
- Errors from MindGrowth are rescued and logged as warnings so agenda formation always continues

## [0.1.6] - 2026-03-23

### Changed
- route llm calls through pipeline when available, add caller identity for attribution

## [0.1.5] - 2026-03-23

### Added
- Dream cycle knowledge promotion phase: promotes high-novelty association discoveries and resolved contradictions to Apollo knowledge graph
- `phase_knowledge_promotion` ingests novel walks (novelty > 0.8) as associations and resolved contradictions as facts
- Dream journal now includes Phase 7: Knowledge Promotion section with promotion count
- Soft guard: phase is a no-op when lex-apollo or legion-data are not loaded

## [0.1.4] - 2026-03-22

### Changed
- Add 7 legion-* runtime dependencies to gemspec (legion-cache, legion-crypt, legion-data, legion-json, legion-logging, legion-settings, legion-transport)
- Update spec_helper to use real sub-gem helpers with Helpers::Lex including all 7 helper modules

## [0.1.3] - 2026-03-21

### Changed
- Spec suite expanded to 1897 examples (0 failures)

## [0.1.2] - 2026-03-18

### Changed
- Enforce MODES enum validation in Imagery::Runners::Imagination#simulate (returns nil for invalid mode)
- Enforce RISK_TOLERANCES enum validation in Imagery::Runners::Imagination#simulate (returns nil for invalid risk_tolerance)

## [0.1.1] - 2026-03-18

### Changed
- Enforce AURORA_TYPES enum validation in AuroraEngine#detect_aurora (returns nil for invalid type)
- Enforce DOMAINS enum validation in AuroraEngine#detect_aurora (returns nil for invalid domain)
- Enforce SPECTRAL_CLASSES enum validation in SkyEngine#discover_star (returns nil for invalid spectral_class)

## [0.1.0] - 2026-03-18

### Added
- Initial release as domain consolidation gem
- Consolidated source extensions into unified domain gem under `Legion::Extensions::Agentic::<Domain>`
- All sub-modules loaded from single entry point
- Full spec suite with zero failures
- RuboCop compliance across all files
