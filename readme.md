# openpilot-zig

Zig rewrite foundation for [`stussysenik/openpilot`](https://github.com/stussysenik/openpilot).

This repository does not claim parity with openpilot yet. The current goal is narrower and defensible: establish a Zig-native runtime, mirror the major source subsystems, wire semantic-release from the start, and keep migration progress explicit in versioned docs.

## Table Of Contents

1. [Why this exists](#why-this-exists)
2. [Current status](#current-status)
3. [Repository layout](#repository-layout)
4. [Getting started](#getting-started)
5. [Commit and release flow](#commit-and-release-flow)
6. [Documentation](#documentation)
7. [Source reference](#source-reference)

## Why This Exists

The source fork is still organized around Python, C++, Cap'n Proto, and process-heavy runtime supervision. This rewrite takes a different path:

- move the shared runtime core into Zig first
- make service orchestration deterministic and testable
- keep simulator-first safety boundaries before vehicle-facing work
- make release metadata, commit conventions, and migration tracking part of the repository baseline

## Current Status

The initial rewrite foundation is in place:

- a Zig workspace builds and runs on Zig `0.15.2`
- the major source domains are mapped into `common`, `cereal`, `system`, and `selfdrive`
- the runtime now includes explicit service descriptors, health transitions, and a typed event bus
- virtual hardware can now be simulated locally without a car, using Zig for execution, Common Lisp for scenarios, and Elixir for telemetry summaries
- the control path now supports replay analysis with risk scoring on top of the virtual hardware loop
- the CLI can report rewrite inventory, service inventory, runtime health, event stream, and roadmap status
- semantic-release and conventional commit tooling are configured for `main`
- progress is tracked in [progress.md](progress.md)

Current rewrite inventory:

| Subsystem | Source | Zig target | Status |
| --- | --- | --- | --- |
| `common` | `common` | `src/openpilot/common` | scaffolded |
| `cereal` | `cereal` | `src/openpilot/cereal` | in-progress |
| `system/manager` | `system/manager` | `src/openpilot/system/manager.zig` | in-progress |
| `system/hardware` | `system/hardware` | `src/openpilot/system/hardware/virtual.zig` | in-progress |
| `selfdrive/control` | `selfdrive/controls` | `src/openpilot/selfdrive/controller.zig` | in-progress |
| `selfdrive/location` | `selfdrive/locationd` | `src/openpilot/selfdrive` | planned |
| `selfdrive/model` | `selfdrive/modeld` | `src/openpilot/selfdrive` | planned |
| `selfdrive/monitoring` | `selfdrive/monitoring` | `src/openpilot/selfdrive` | planned |
| `tools/cli` | `tools` | `src/openpilot/app.zig` | in-progress |

## Repository Layout

```text
.
├── .github/workflows
├── docs
├── src/openpilot
│   ├── cereal
│   ├── common
│   ├── selfdrive
│   └── system
├── tools
├── build.zig
├── package.json
├── progress.md
└── readme.md
```

## Getting Started

```bash
zig build
zig build test
zig build run -- overview
zig build run -- services
zig build run -- health
zig build run -- events
zig build run -- simulate
zig build run -- simulate-trace
zig build run -- replay
zig build run -- replay-trace
zig build run -- roadmap
npm install
npm run sim:export
npm run sim:run
npm run sim:telemetry
npm run replay:run
npm run replay:summary
npm run release:dry
```

## Commit And Release Flow

This repository uses conventional commits and semantic-release.

Use commit messages such as:

- `feat(runtime): add deterministic service manager`
- `fix(control): clamp braking output`
- `docs(progress): update subsystem tracker`
- `chore(release): 0.1.0 [skip ci]`

Release automation lives in:

- `.github/workflows/release.yml`
- `release.config.cjs`
- `commitlint.config.cjs`

## Documentation

- [progress.md](progress.md): rewrite tracker and current milestone state
- [contributing.md](contributing.md): branch and commit expectations
- [docs/architecture.md](docs/architecture.md): current runtime design direction
- [docs/source-map.md](docs/source-map.md): source fork to Zig module mapping
- [docs/roadmap.md](docs/roadmap.md): staged migration plan
- [tools/scenarios/virtual_commute.lisp](tools/scenarios/virtual_commute.lisp): Common Lisp scenario definition
- [tools/elixir/telemetry_summary.exs](tools/elixir/telemetry_summary.exs): Elixir telemetry summarizer for simulator traces
- [tools/elixir/replay_summary.exs](tools/elixir/replay_summary.exs): Elixir control replay summarizer

## Source Reference

- source fork: <https://github.com/stussysenik/openpilot>
- source base project: <https://github.com/commaai/openpilot>
