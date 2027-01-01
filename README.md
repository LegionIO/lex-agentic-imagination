# lex-agentic-imagination

Domain consolidation gem for imagination, creativity, and offline simulation. Bundles 17 source extensions into one loadable unit under `Legion::Extensions::Agentic::Imagination`.

## Overview

**Gem**: `lex-agentic-imagination`
**Version**: 0.1.38
**Namespace**: `Legion::Extensions::Agentic::Imagination`

Imagination disables remote invocation and MCP tool discovery at the extension
root. Hosts that support parent policy inheritance apply this default to
nested runners in the same gem. Local clients and scheduled jobs still run.

Runners retain their existing operation names. Support code lives in domain
Helpers, with the same receiver state and injected clients. Extra keyword context
is accepted without removing existing positional helper calls. Routine mutation
summaries are visible at info; reads and selection detail use debug. Rejections
and storage errors use the native warning/error paths.

`Imagery::Client#simulate` returns `{ success: false, error: :invalid_mode }` or
`:invalid_risk_tolerance` for invalid selectors and writes no simulation history.
Valid simulation fields remain unchanged. Bare Liminal runners retain their own
default engine between calls.

The optional `Helpers::CrossModule` handoffs call the actual recipient operations.
New concepts enter Greenhouse as hypotheses; harvested bloom rows enter Garden
as ideas. `imagery_to_prospection` also needs explicit `time_horizon:`,
`predicted_valence:` and `predicted_arousal:`. A recommendation alone leaves the
handoff deferred instead of inventing forecast measurements.

## Sub-Modules

| Sub-Module | Source Gem | Purpose |
|---|---|---|
| `Imagination::Dream` | `lex-dream` | Nine-phase dream cycle with memory consolidation, agenda formation, reflection and narration |
| `Imagination::Creativity` | `lex-creativity` | Creative ideation and novel combination generation |
| `Imagination::Imagery` | `lex-imagination` | Offline simulation and mental imagery of non-present scenarios |
| `Imagination::MentalSimulation` | `lex-mental-simulation` | Detailed mental simulation engine |
| `Imagination::TimeTravel` | `lex-mental-time-travel` | Episodic future thinking and past recollection |
| `Imagination::Prospection` | `lex-prospection` | Forward simulation for prospective thought |
| `Imagination::EmbodiedSimulation` | `lex-embodied-simulation` | Barsalou grounded cognition — sensorimotor concept simulation |
| `Imagination::Lucidity` | `lex-cognitive-lucidity` | Metacognitive clarity and lucid awareness |
| `Imagination::Origami` | `lex-cognitive-origami` | Folding and refolding knowledge structures |
| `Imagination::Alchemy` | `lex-cognitive-alchemy` | Transmutation of concepts into new forms |
| `Imagination::Genesis` | `lex-cognitive-genesis` | Concept origination and creation |
| `Imagination::Greenhouse` | `lex-cognitive-greenhouse` | Controlled growth environment for ideas |
| `Imagination::Garden` | `lex-cognitive-garden` | Seed-to-plant lifecycle — nurturing and wilting of ideas |
| `Imagination::Aurora` | `lex-cognitive-aurora` | Emergent illumination patterns |
| `Imagination::Volcano` | `lex-cognitive-volcano` | Pressure buildup and creative eruption |
| `Imagination::Liminal` | `lex-cognitive-liminal` | Threshold and transition states |
| `Imagination::Constellation` | `lex-cognitive-constellation` | Pattern recognition across dispersed concepts |

## Installation

Use Ruby 3.4 or later. The gem requires `legion-settings` 1.4.5 or later,
`legion-logging` 1.5.0 or later and `legion-llm` 0.16.61 or later.
Add the second gem for dream cycles.

The full development suite's disposable persistence examples require the native
`legion-data` 1.11.24 test lifecycle and current-store named-model binding. This
test requirement does not change the runtime dependency floor.

```ruby
gem 'lex-agentic-imagination'
gem 'lex-agentic-memory', '>= 0.2.5'
```

## Scheduled work

The LegionIO host discovers the following local timers. Set a positive finite
number of seconds under `extensions.agentic.imagination`. Each timer reads its
interval at startup. A standalone client runs only when called.

| Setting | Default interval | Operation |
|---|---|---|
| `dream.cycle_interval` | 300 seconds | `execute_dream_cycle` runs nine phases for fresh evidence and compacts prior notes when only earlier dreams remain. |
| `mental_simulation.maintenance_interval` | 300 seconds | `prune_completed` removes at most one completed, failed or aborted simulation and reports the count. Pending simulations stay in the engine. |
| `time_travel.maintenance_interval` | 60 seconds | `update_mental_time_travel` decays waypoint vividness. |
| `prospection.decay_interval` | 300 seconds | `update_prospection` applies decay to scenarios. |
| `alchemy.decay_interval` | 120 seconds | `decay_all` |
| `aurora.decay_interval` | 60 seconds | `fade_all` |
| `creativity.maintenance_interval` | 30 seconds | `creative_tick` |
| `embodied_simulation.maintenance_interval` | 60 seconds | `update_embodied_simulation` |
| `greenhouse.maintenance_interval` | 120 seconds | `tend_greenhouse` |

Callers using the time travel runner directly should use
`Legion::Extensions::Agentic::Imagination::TimeTravel::Runners::MentalTimeTravel`.

### Dream agenda

The scheduled actor submits `execute_dream_cycle` to `Legion::Runner` with
task generation enabled and relationship checks disabled. The job engine
emits `task.failed` for failures. It records `task.exception` for a raised
exception when Data is connected and the function is registered.

The public timer has no direct observations of the partner's behavior. It
reports the identity check as skipped and leaves the entropy history alone.
Local callers with an established Self baseline can pass current numeric
measurements under `identity_observations:` to `execute_dream_cycle`, or
`observations:` to `phase_identity_entropy_check`. Only previously observed
dimensions with values from 0 through 1 contribute. The caller retains
ownership of the baseline. Neither the prompt nor the journal includes the
supplied measurement fields.

Dream operations use `Legion::LLM::Helper#llm_chat` with tools and debate
disabled. Workflow forecasts use a structured check selection. Other
operations request plain text. Executive owns tool-assisted work
for approved goals. A public dream cannot dispatch a tool or act for a person.
Routing and provider errors propagate to the caller. When the model returns
both agenda lines and a reflection, one inference supplies both phases.
A completed agenda without a reflection falls back to a separate journal
request. Both paths prepare the journal before writing agenda traces. At the
prepared-reply boundary, an explicitly supplied nil, blank, non-text or invalidly
encoded reflection defers without another request. An omitted prepared value
keeps the normal journal request. Valid completed prose rejected by screening
retains the configured bounded recovery policy. The cycle accepts
assistant text only when the response has no tool calls and its stop reason
is `end_turn` or `stop_sequence`. A partial or empty agenda or journal reply
defers the cycle without marking evidence as reviewed. An incomplete
compaction reply leaves that batch pending, even when a line already looks
complete. Earlier committed batches keep their checkpoints. Pending items
take priority over compaction on retry.

When the service is offline or a completed reply has no usable suggestions,
the cycle derives items from memory and phase results.

Pending items retain their place. If Mind Growth is loaded, a measured
`architectural_gap` can reserve a slot alongside fresh work. Other findings
fill spare slots by weight. A new failure receipt can prompt a technical
review before compaction, even without a new conversation. Repeating the same
measurement within the selection window does not create another finding.
Consolidation preserves category, model, coverage and the source measurement.

When a repository review compares two changes, its checkpoint records the
exact comparison and marks the underlying check history as covered. Losing
permission to use the comparison source cannot create a new question from
that same history. A different comparison or a changed history can still
earn a review. An earlier generic question leaves the first comparison
eligible. This applies to new checkpoints. Older journal entries stay
unchanged. A passing check alone cannot establish a runtime repair.

### Reviewing a workflow forecast

When Mind Growth provides a linked Synapse challenge, the next technical
review separates its prediction, the result used to grade it, the grade,
and any later completion. A prediction of failure can be correct even if a
subsequent delivery succeeds. Missing fields stay unknown. A difference
between forecast and observation leaves the cause open.

Fresh observations and queued agenda items take priority. The technical
review keeps whole receipts within `context.prompt_bytes` and
`agenda_max_items`. It asks the standard router for structured output.
The model chooses a distinguishing check using the current measurements
and earlier questions. The journal takes the measurements directly from
the receipts. A selected check for an open delivery is also saved in its
agenda trace. A recovery adds context without creating a new task.

Language and Self receive the validated question in the same review,
even when its source is a recovery or another finding has a higher
agenda weight. If Self cannot admit that question, Phase 8 reports
`workflow_check_withheld`. The primary reflection and other agenda
items retain their own checks.

An invalid selection or a rejected review leaves the evidence pending.
The next eligible cycle can retry it. New workflow journal entries keep
the original recovery signature and mark that the comparison was tracked.
When the independent result arrives later, the same receipt can gain one
review of the completed comparison. An old signature alone contains no
information about when grading finished. It stays acknowledged on upgrade.
Public reviews have no permission to change personal memory, call tools
or retry the operation they describe.

### Technical findings and prompt limits

Fresh observations and work cues go first. Imagination reserves space
for whole measured findings and recoveries before fitting earlier notes.
A combined agenda and journal request covers only the reports it receives.
Other findings stay eligible, even when the model returns fewer suggestions
than requested.

When a technical review cannot fit a single record within
`context.prompt_bytes`, the runner raises an argument error before inference.
The next cycle can admit the pending evidence after the budget increases.
An oversized report does not block smaller findings that fit.

### Journal and recovery

The journal's agenda section puts the proposed question before its description
and other details. An oversized question stays intact in Memory, with a
notice in the journal.
Only observed outcomes can confirm a recovery.
After a tracked success ends a failure streak, the next dream can cite that
outcome and the earlier question. Later successes for the same recovery do
not create another agenda item or repeat the review. Empty cycles run their
local checks without asking a model to infer work or writing blank journals.

Self can nominate an existing question or check from the selected observations.
Language versions 0.1.18 and later screen the prepared reflection. If Language rejects an
ordinary free-text reflection, it can generate one replacement from its own screened
observations, proposals and prior narrations. The replacement uses Language's
narrator settings. The agenda stays local to that attempt until the
reflection passes. Rejected prose stays out of the new request and journal.
When Defense is loaded, Imagination also screens generated checks before
adding them to the agenda. The journal records both final phases. Apollo
provides optional knowledge promotion. The background cycle skips an absent
Memory extension or a personal store. If the installed client cannot open
a fresh store, the job fails.

For a tracked `execute_dream_cycle` job, the runner returns `task.skipped`
when no observations need review, the cycle is already running, compaction
has no eligible batch or the work has gone stale. Shutdown returns
`task.cancelled`. Both outcomes stay out of success and failure history.
An earlier completed batch still counts when only the remainder is waiting.
Rejected replies and storage errors remain failures. Standalone callers
keep the symbolic statuses and phase details shown below.

### Run one cycle

This example uses an injected store and disables journal writes for the call.

```ruby
require 'legion/extensions/agentic/memory/trace'
require 'legion/extensions/agentic/imagination'

store = Legion::Extensions::Agentic::Memory::Trace::Helpers::Store.new
memory = Legion::Extensions::Agentic::Memory::Trace::Client.new(store: store)
client = Legion::Extensions::Agentic::Imagination::Dream::Client.new(memory: memory)
Legion::Settings.with_overlay(extensions: { agentic: { imagination: { dream: { journal_enabled: false } } } }) do
  result = client.execute_dream_cycle
  result.dig(:phases, :consolidation_commit, :traces_written)
end
```

## Following a dream cycle

Look for `[agentic][imagination][dream]` in the host log. At debug level,
`action=select_evidence` reports the candidate and admitted counts. Each
`prior_offsets` value counts back from the newest eligible journal cycle,
starting at one. `action=dream_prompt` compares the category counts before
and after packing. Its data size covers the JSON portion. Dispatch entries
measure the complete prompt and system instruction separately in UTF-8 bytes.
Phase and model durations use a monotonic clock in milliseconds.

Info entries distinguish a prepared agenda, an acknowledged Memory write,
a written journal and a committed compaction batch. A rejected or failed
model response produces a warning. Check the phase result before assuming a
write succeeded. Actor selection and the direct job result are separate events.

## Configuration

Each component reads its section under `extensions.agentic.imagination`. Set only
the keys you want to change. Timer intervals are positive numbers of seconds,
read when the host starts an actor. Limits are nonnegative integers. Scores
and rates use the range 0 to 1 unless specified otherwise.

```json
{
  "extensions": {
    "agentic": {
      "imagination": {
        "dream": { "cycle_interval": 600, "journal_enabled": false },
        "mental_simulation": { "max_history": 0, "max_steps_per_sim": 20 },
        "time_travel": { "maintenance_interval": 120, "vividness_decay": 0 }
      }
    }
  }
}
```

### Dream settings

Set these keys under `extensions.agentic.imagination.dream`. Overrides apply
to both the scheduled runner and standalone clients.

| Key | Default | Effect |
|---|---|---|
| `cycle_interval` | `300` | Time between scheduled dreams. |
| `agenda_max_items` | `5` | Maximum retained items. Zero skips agenda generation. |
| `growth_reserve` | `1` | Slots reserved for new measured findings. At least one open slot remains available for fresh work. Zero leaves only spare slots for growth. |
| `contradiction_pair_limit` | `3` | Maximum distinct public pairs compared per cycle. Zero disables comparison. A pair shared by several topics is checked once. |
| `surfacing_weight` | `0.7` | Agenda weight for an unresolved contradiction. |
| `association_walk_hops` | `12` | Maximum walk depth. Zero skips traversal. |
| `association_novelty_threshold` | `0.65` | Minimum score for a new association. |
| `association_depth_weight` | `0.4` | Share of novelty assigned to depth. Trace type diversity gets the remainder. |
| `promotion_novelty_threshold` | `0.8` | Associations must exceed this score to reach Apollo. |
| `consolidation_candidate_threshold` | `5` | Minimum reinforcement count for a weakened episodic trace. |
| `unresolved.episodic_intensity`, `unresolved.low_confidence` | `0.5`, `0.4` | Select unreinforced traces for the audit and walk when episodic intensity reaches the first threshold or confidence falls below the second. |
| `unresolved.high_intensity` | `0.6` | Also flag unreinforced traces of any type at this intensity. |
| `unresolved.negative_valence`, `unresolved.negative_max_reinforcements` | `-0.3`, `1` | Flag semantic and procedural traces below this valence with at most this many reinforcements. |
| `contradiction_resolution_strategy` | `recency_weighted` | Recency or intensity weighting for mechanical decisions. |
| `contradiction_recency_weights` | `recency_weighted: 0.6`, `intensity_weighted: 0.3`, `balanced: 0.5` | Recency's share for each strategy. Intensity gets the remainder. |
| `contradiction_strength_change` | `0.1` | Increase the winning trace's strength and decrease the other by this amount. |
| `contradiction_valence_threshold` | `0.3` | Minimum absolute valence on both traces. |
| `contradiction_resolution_margin` | `0.1` | Scores within this margin remain unresolved. |
| `partition_ttl` | `604800` | Lifetime in seconds for temporary dream records. |
| `journal_enabled` | `true` | Set to `false` to skip journal narration and disk writes. |
| `journal_item_bytes` | `16384` | Positive UTF-8 byte limit for the displayed content of each agenda item. Model input limits are independent. |
| `combine_agenda_and_journal` | `true` | Request one response with agenda lines followed by a reflection. Set to `false` to request the two separately. |
| `recover_rejected_reply` | `true` | Allow one replacement for a completed reflection or summary rejected by validation. Incomplete turns and provider errors remain failures. |
| `journal_directory` | `logs/dreams` | Relative paths resolve against the working directory at write time. |

The audit uses `extensions.agentic.memory.trace.starting_strengths.episodic`
to decide whether an episodic trace has weakened.

### Dream evidence and compaction

The scheduled actor ranks distinct work memories by relevance, recency and
recent use. With a positive novelty weight, a fresh batch excludes observations
already reviewed in the selection window. Earlier narrations still provide
context. Eligible direct observations and imprints supply
work cues such as objectives, constraints and outcomes. The model receives the
same sample in agenda formation and narration. The narration also receives this
cycle's proposed checks. An agenda item never clears an unresolved source.

A backlog can take more cycles to review than `context.selection_window`.
The selector checks older journal headers for the current observations and
work cues. It reads evidence signatures and compares the journal date with
the original event time. Reinforcing the same record cannot restart its
review. A later event with the same wording can qualify once the recent
window has passed. A changed failure receipt or a tracked recovery can
also prompt a new review. Older prose stays out of the prompt.

Earlier proposed checks are read from semantic agenda traces carrying the
same journal scope. They appear under `previous_checks`, separate from new
observations. A new outcome can challenge an earlier proposal after restart.
Unscoped legacy notes remain eligible for compaction only. Set
`context.previous_checks_limit` to zero to omit these reminders or
`context.history_limit` to zero to omit both checks and narration history.

For example, a failed second startup can suggest repeating an upgrade on
an empty database. On a later cycle, a successful second startup is the
observation. The proposed test remains a question about how it succeeded.

Within the recent journal window, the actor keeps the latest occurrence of
each distinct reflection and presents them in chronological order. It
compares a new reply with complete reflections from the same scope, even
when the prompt budget left one out. A clipped excerpt cannot establish an
exact match. If the model repeats a reflection, the journal records a short
notice alongside the new evidence. The notice stays out of future prompts
and compaction. The actor keeps the evidence signatures and makes no extra
model request.

The Memory actors own decay and tier migration. A dream reads the current
store and marks new consolidation candidates. It ranks candidates by the best
possible score before processing their full text. This lets it stop once the
remaining records cannot outrank the current selection.
A scan reuses signatures and relevance for identical visible excerpts. It
checks privacy and ranks each trace separately. At most `context.trace_limit`
excerpts are held for reuse until the scan ends.

With Memory 0.2.8 or later, a cold local dream can read a rotating backlog
page, recent work and visible linked traces without loading the entire store.
Memory owns these bounds in `extensions.agentic.memory.dream_window`.
Imagination caps the size of the rotating page at the positive trace limit.
It gives the oldest eligible, unreviewed observation the first place before
ranking other work. A record left out of the packed input becomes the start
of the next page. This also applies when a sweep takes longer than the
history window. Repeated excerpts count once.
An interrupted or rejected model call leaves the cursor in place. At commit,
Memory checks that the selected observations, work cues and links are still
current. A changed source invalidates that window. An ordinary write failure
can retry the same view. Explicitly injected and earlier stores keep their
existing behavior.

Compaction requests its own chronological stream so a recent work page cannot
skip older proposals. Entries sharing a timestamp retain their original order
by digest. Defense 0.1.13 or later checks earlier generated text for eligibility
before reuse. Ineligible text stays out of subsequent prompts while its
evidence signatures remain available. No historical file is rewritten.

When the audit selects observations, the association walk starts at the most
intense eligible observation with a usable public link in the same Memory
partition. It checks at most `context.trace_limit` candidates and runs one
walk. An empty or disconnected audit batch skips the walk. Standalone calls
without a batch retain the unresolved-trace lookup. Memory applies its configured
`trace_query.min_strength` to linked traces. The novelty threshold still
determines which paths receive reinforcement. Before promotion to Apollo,
the runner checks that each link and its endpoints are still public and present.

Public observations retain their original source occurrences locally even when
equal wording occupies one prompt row. Agenda requests add temporary citation
labels to the existing public observations and conflict projection; original
roots and association paths stay out of the model input. A stored proposal is a
`derived_summary` interpretation, never another direct observation. Unknown or
forged citations retain only an unsupported idea. More than six roots stay
unknown rather than appearing as truncated complete support. A local path is
attached only when every original node is represented by the cited admitted
observations; this does not mean the model saw or selected a graph.

Apollo promotion rereads the original public path or pair and refuses changed,
missing or newly restricted sources. Generated contradiction reasoning uses
the supported `concept` type with explicit interpretation context. Memory
0.2.27 or its preserving successor must be loaded before enabling these derived
agenda writes. Retain that reader when restoring an older Imagination writer.

With a verified host identity, agent and infra modes can read each other's
recent narrations for the same owner, machine and Memory partition. This
preserves the original files and chronological order. Compaction checkpoints
remain separate. Standalone, worker, lite and unresolved clients retain their
exact scope.

On shutdown an active request can finish. The cycle defers before another
phase or journal request. Once Memory accepts the agenda, the cycle saves
the prepared journal and signatures even if shutdown interrupts a later phase.
A completed compaction batch keeps its checkpoint.

Only one cycle at a time runs on a given client or on the hosted runner.
An overlapping call returns `deferred` with reason `cycle_active`. If the
local Memory flush fails after staging the agenda, the same client or hosted
runner can finish it on the next call. It reuses the staged trace IDs and
records the evidence signatures without another inference call. The receipt
holds no journal prose. It expires after `partition_ttl` and is discarded
when the store, scope or session changes or a required trace disappears.
A later proposal with the same text gets a new ID. This agenda recovery is
local to a running process. Compaction retains its separate receipt on disk.

Unscoped legacy Markdown is left untouched. Earlier suggestions in the current public
Memory partition can still be compacted. Owner-tagged rows and personal stores
are excluded. GAIA's personal narrator continues to handle private partner
evidence separately by agent, partner and project.

When the remaining material is earlier dream output, the actor groups notes
into bounded chronological batches. Each batch can produce several questions,
checks or conflicts. A successfully written `compact-*.md` journal file marks
the last source processed. Retain these files to retain progress across restarts.
The existing `.compact-<scope>.lock` file also records the current input claim.
Its file lock covers brief receipt and checkpoint updates; inference and live
source reads run unlocked. Another worker cannot submit a claimed batch.
A completed answer can finish its checkpoint after a write failure without
another model request, after the sources are checked again. An accepted file
is reconciled by its attempt marker if receipt retirement was interrupted.
A completed claim finishes its recorded notes before another batch is selected.
New notes and changed input or batch limits cannot enlarge that claim. Its
recorded input limits reproduce the submitted projection; current source
eligibility and summary limits still apply. New notes remain pending for a
later cycle.
An earlier receipt without input limits can recover an exact current or
unlimited projection. If its records remain eligible but an earlier clipped
projection cannot be checked, `source_policy_changed` retains the completed
answer until those input limits are restored. It does not authorize redispatch.
An uncertain submission returns `busy` with reason `unknown_dispatch` and
retains the receipt across restart. Time passing, new notes and another process
do not authorize a repeat. Reconcile the original submission before retrying.
Writers sharing this directory must all understand these receipts. Quiesce older
compaction writers before upgrading or restoring an older package. Writers before
0.1.34 ignore in-flight claims once the file lock is released; 0.1.34 can discard
a completed claim when its selected window changes. All writers sharing recovery
must use 0.1.35 or later. The recovery checks cover process
restart, not machine failure or power-loss guarantees.
When the host verifies the same owner, machine and Memory partition in
agent and infra modes, the later checkpoint applies to the legacy notes
visible in both modes. Each mode retains its own position for scoped notes
and journal entries. Other owners and machines stay separate.
Late imports older than the saved position are outside the forward scan.
Compaction leaves the source notes intact, creates no agenda traces, and never
feeds its own summaries into another compaction. A failed batch remains pending.
An agenda proposal counts as one note. Its screened question leads, followed
by the screened description when distinct and within `compaction.source_bytes`.
If the full question exceeds that limit or prevents a minimum batch from
fitting the encoded prompt, the note stays in Memory. The compaction result
reports counts under `retained` by reason (`question_source_bytes` or
`question_prompt_bytes`). Later eligible notes can advance the checkpoint.

Starting in 0.1.27, a batch that passes an oversized question saves its
timestamp, digests and limiting settings in the same Markdown checkpoint.
Raising or removing the relevant limit lets the next compaction revisit
that question. Reducing the minimum batch size can also let a complete
question fit the prompt. A lone question waits for enough new notes to
meet the configured minimum. The original text stays in Memory.

Before accepting a summary, Imagination rereads the submitted agenda notes
and journal reflections. If the material changes, disappears or moves to
another scope, the batch waits with reason `stale_source` or
`stale_question` for a reconsidered question. Reinforcement and decay alone
do not invalidate a note. The selection and commit logs share a signature
of the ordered source keys so equal input lengths can be distinguished.
A successful batch records which reconsidered questions it used.
Keep the `-q` numbered files
alongside ordinary checkpoints so restarts retain both records.
Earlier releases did not identify skipped questions, so their checkpoints
retain their original position. Scoped questions remain eligible for the
normal previous-check lookup.

Description-only notes retain their existing UTF-8 excerpt behavior.
Only usable reflections count toward the batch. A read failure stops the
scan before it can advance past that entry. A final group below the minimum
waits for another source. When the byte budget prevents a complete minimum
batch, the compactor reports `prompt_too_small`.

Agenda and journal requests share the same observations and work cues.
By default each JSON payload can use 860,000 UTF-8 bytes, including escaping
and separators. Selection packs whole records and leaves omitted evidence
eligible for later cycles. If no new record can fit, the cycle reports a
size error. Increase `context.prompt_bytes` or set `context.trace_bytes` to
limit individual excerpts. This budget excludes the prompt instructions.
When the active JSON serializer adds indentation, the selector measures the
projected payload including that whitespace. A custom row size remains in
force. The byte check leaves the serializer, journal keys and earlier
receipts unchanged.

Imagination 0.1.18 reads existing summary files without rewriting them.
It accepts tabs, spaces or no whitespace around the first pipe and saves new
lines as `CHECK | Compare readers.`, `QUESTION | What changed?` or
`CONFLICT | The dates differ.` Additional pipes in the text stay intact.
Both the original and formatted lines must fit `summary_bytes`. If a completed
reply fails validation, the cycle can spend one remaining
`max_batches_per_cycle` slot on a correction. For excess summaries, it
retries the oldest notes up to `max_summaries_per_batch`, respecting
`min_batch_size`. A group too small to split stays whole. Other format
errors retry the same notes. The rejected text is excluded. Only the
accepted portion advances the checkpoint. With no available slot or a
second rejection, the entire batch stays pending. The rejection reason distinguishes
`summary_format`, `summary_count`, `summary_bytes` and `unusable_summary`.

The agenda and journal each request at most 32,768 output tokens by default.
A smaller host limit takes precedence. Set `context.max_output_tokens` to
`null` to inherit the host allowance. This setting leaves the input intact.
The router checks the input and reserved output together before ranking
eligible offerings. Compaction has its own output limit.
Conflict checks use the same public fields and require both observations.
Compaction reads the reflection directly, independently of the journal
excerpt setting. Legion LLM checks the request against its published inventory
and chooses the route.

Configure these selection and compaction defaults under `extensions.agentic.imagination.dream` through
Legion Settings. The actor reads limits on each cycle. A timer interval change
takes effect at actor startup.

```json
{
  "context": {
    "trace_limit": 64,
    "history_limit": 12,
    "previous_checks_limit": 5,
    "selection_window": 24,
    "recent_limit": 16,
    "trace_bytes": null,
    "history_bytes": null,
    "prompt_bytes": 860000,
    "max_output_tokens": 32768,
    "half_life_seconds": 86400,
    "weights": { "relevance": 0.45, "recency": 0.25, "novelty": 0.30 }
  },
  "compaction": {
    "enabled": true,
    "min_batch_size": 2,
    "batch_size": 8,
    "max_batches_per_cycle": 2,
    "max_summaries_per_batch": 3,
    "source_bytes": null,
    "prompt_bytes": null,
    "summary_bytes": 4096,
    "max_output_tokens": null,
    "context_limit": 3
  }
}
```

A `null` byte limit leaves that field uncapped by Imagination. A positive
integer sets a UTF-8 byte limit. `context.prompt_bytes` limits the encoded
JSON for the agenda, journal and conflict checks. `compaction.prompt_bytes` limits the
whole compaction user message. `summary_bytes` applies to each output line.
Leave `compaction.max_output_tokens` at `null` to use the standard LLM output allowance
or supply a positive token count for compaction.

`context.history_limit` controls earlier narrations. Zero disables journal
history. `compaction.context_limit` bounds both the newest summary files
examined and the distinct lines sent to the agenda and journal. Repeated
lines with the same type and wording use one slot. Zero omits them.
To turn off compaction altogether, set
`compaction.enabled` to false. A disabled journal also disables compaction.
With default limits, 378 eligible short notes require 48 successful requests
across 24 compaction cycles. The selector can look ahead one minimum group
in each source stream to avoid leaving a final note alone. The model still
receives at most eight notes per call and two calls per cycle by default.
If the router cannot admit a batch, its checkpoint stays put. Lower
`batch_size` for deployments with smaller windows.

### Mental simulation settings

Set these keys under `extensions.agentic.imagination.mental_simulation`.

| Key | Default | Effect |
|---|---|---|
| `maintenance_interval` | `300` | Time between pruning runs. |
| `max_simulations` | `100` | At capacity, reclaim the oldest completed, failed or aborted simulation. Concurrent callers share the limit. With no free slot the runner returns `max_simulations_reached`. Zero prevents creation. |
| `max_steps_per_sim` | `50` | Maximum steps per simulation. |
| `max_history`, `report_limit` | `500`, `5` | Archive size and default ranked report size. Zero disables the corresponding output. |
| `default_predicted_outcome`, `default_confidence`, `default_risk` | `success`, `0.5`, `0.1` | Initial step values when omitted. |
| `min_confidence`, `risk_threshold` | `0.5`, `0.6` | Completion requires at least this confidence and less than this risk. |
| `abort_confidence` | `0.7` | A predicted failure above this confidence aborts the simulation. |

### Time travel settings

Set these keys under `extensions.agentic.imagination.time_travel`.

| Key | Default | Effect |
|---|---|---|
| `maintenance_interval` | `60` | Time between vividness updates. |
| `max_journeys`, `max_waypoints_per_journey` | `50`, `20` | Bound retained journeys and waypoints. A zero limit prevents new entries of that kind. |
| `max_history`, `report_limit` | `200`, `5` | Archive and recent vividness window size, and default ranked report size. |
| `default_perspective`, `default_emotional_charge` | `field`, `0.0` | Use `field` or `observer` and a charge from -1 to 1. |
| `default_vividness`, `default_confidence` | `0.5`, `0.5` | Independent defaults for new waypoints. |
| `vividness_floor`, `vividness_decay` | `0.1`, `0.015` | Minimum vividness and amount lost on each update. |
| `temporal_discount`, `construction_error_rate` | `0.02`, `0.1` | Vividness lost per day of distance and the probability of a constructed detail for a manually added waypoint. Explicit `constructed` values take precedence. |
| `emotional_threshold`, `distant_after_days` | `0.5`, `365` | Minimum absolute emotional charge for enhancement and the distance beyond which a waypoint is distant. |

## Development

```bash
bundle install
bundle exec rspec
bundle exec rubocop
```

## License

MIT
