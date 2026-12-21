# lex-agentic-imagination

Domain consolidation gem for imagination, creativity, and offline simulation. Bundles 17 source extensions into one loadable unit under `Legion::Extensions::Agentic::Imagination`.

## Overview

**Gem**: `lex-agentic-imagination`
**Version**: 0.1.14
**Namespace**: `Legion::Extensions::Agentic::Imagination`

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

Use Ruby 3.4 or later. Bundler installs `legion-settings` 1.4.5 or later and
`legion-logging` 1.5.0 or later. Add the second gem for dream cycles.

```ruby
gem 'lex-agentic-imagination'
gem 'lex-agentic-memory', '>= 0.2.4'
```

## Scheduled work

The LegionIO host discovers the following local timers. A standalone client runs only when called.

| Component | Default interval | Operation |
|---|---|---|
| Dream | 300 seconds | `execute_dream_cycle` processes nine phases when a Memory store is available. |
| Mental simulation | 300 seconds | `prune_completed` removes at most one completed, failed or aborted simulation and reports the count. Pending simulations stay in the engine. |
| Time travel | 60 seconds | `update_mental_time_travel` decays waypoint vividness. |
| Prospection | 300 seconds | `update_prospection` applies decay to scenarios. |

Callers using the time travel runner directly should use
`Legion::Extensions::Agentic::Imagination::TimeTravel::Runners::MentalTimeTravel`.

### Dream agenda

When the optional Legion LLM service has started, the dream uses one
`Legion::LLM.chat` request per agenda, contradiction or journal narrative, with
tool calls disabled. If the model is unavailable or returns no usable agenda,
the cycle derives items from memory and phase results.

The dream's own items take priority in the agenda. If Mind Growth is
loaded, its highest-weight `architectural_gap` findings fill the remaining slots.
Consolidation preserves their category, model and coverage as semantic traces.
Self, Language and Apollo provide optional identity, reflection, narration and
knowledge promotion. A missing Memory store skips the cycle.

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
  result[:phases][:consolidation_commit][:traces_written]
end
```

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
| `journal_directory` | `logs/dreams` | Relative paths resolve against the working directory at write time. |

The audit uses `extensions.agentic.memory.trace.starting_strengths.episodic`
to decide whether an episodic trace has weakened.

### Mental simulation settings

Set these keys under `extensions.agentic.imagination.mental_simulation`.

| Key | Default | Effect |
|---|---|---|
| `maintenance_interval` | `300` | Time between pruning runs. |
| `max_simulations` | `100` | At capacity, reclaim the oldest terminal simulation. With no free slot the runner returns `max_simulations_reached`. Zero prevents creation. |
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
