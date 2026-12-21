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

## Actors

- `Imagination::Dream::Actor::DreamCycle` runs `execute_dream_cycle` every 300 seconds.
- `Imagination::MentalSimulation::Actor::Maintenance` removes at most one completed, failed or aborted simulation every 300 seconds. It preserves pending simulations.
- `Imagination::TimeTravel::Actor::Maintenance` calls `Runners::MentalTimeTravel.update_mental_time_travel` every 60 seconds.
- `Imagination::Prospection::Actor::Decay` runs `update_prospection` every 300 seconds.

### Dream agenda

The scheduled cycle needs a memory store. When Legion LLM is available, it uses
`Legion::LLM.chat` with tool calls disabled. If the model is unavailable or
returns no usable agenda, the cycle derives items from memory and phase results.

The dream's own items take priority in the five-item agenda. If Mind Growth is
loaded, its highest-weight `architectural_gap` findings fill the remaining slots.
Consolidation preserves their category, model and coverage as semantic traces.
The journal is written under `logs/dreams` in the host's working directory.

## Installation

```ruby
gem 'lex-agentic-imagination'
```

## Development

```bash
bundle install
bundle exec rspec
bundle exec rubocop
```

## License

MIT
