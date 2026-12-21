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

Use Ruby 3.4 or later. Add the second gem for dream cycles.

```ruby
gem 'lex-agentic-imagination'
gem 'lex-agentic-memory', '>= 0.2.4'
```

## Scheduled work

The LegionIO host discovers the following local timers. A standalone client runs only when called.

| Component | Interval | Operation |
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

### Dream settings

Set these keys under `extensions.agentic.imagination.dream`. Overrides apply
to both the scheduled runner and standalone clients.

| Key | Default | Effect |
|---|---|---|
| `agenda_max_items` | `5` | Maximum retained items. Zero skips agenda generation. |
| `association_walk_hops` | `12` | Maximum walk depth. Zero skips traversal. |
| `association_novelty_threshold` | `0.65` | Minimum score for a new association. |
| `consolidation_candidate_threshold` | `5` | Minimum reinforcement count for a weakened episodic trace. |
| `contradiction_resolution_strategy` | `recency_weighted` | Recency or intensity weighting for mechanical decisions. |
| `contradiction_valence_threshold` | `0.3` | Minimum absolute valence on both traces. |
| `contradiction_resolution_margin` | `0.1` | Scores within this margin remain unresolved. |
| `partition_ttl` | `604800` | Lifetime in seconds for temporary dream records. |
| `journal_enabled` | `true` | Set to `false` to skip journal narration and disk writes. |
| `journal_directory` | `logs/dreams` | Relative paths resolve against the working directory at write time. |

## Development

```bash
bundle install
bundle exec rspec
bundle exec rubocop
```

## License

MIT
