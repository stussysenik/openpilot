# openpilot-zig

Zig rewrite foundation for [`stussysenik/openpilot`](https://github.com/stussysenik/openpilot).

This repository does not claim parity with openpilot yet. The current goal is narrower and defensible: establish a Zig-native runtime, mirror the major source subsystems, wire semantic-release from the start, and keep migration progress explicit in versioned docs.

## Table Of Contents

1. [Why this exists](#why-this-exists)
2. [Current status](#current-status)
3. [Repository layout](#repository-layout)
4. [Getting started](#getting-started)
5. [Commit and release flow](#commit-and-release-flow)
6. [OpenSpec Loop](#openspec-loop)
7. [Auto-documentation](#auto-documentation)
8. [Documentation](#documentation)
9. [Source reference](#source-reference)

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
- Bun is now the default package manager and script runner for tooling and release automation
- virtual hardware can now be simulated locally without a car, using Zig for execution, Common Lisp for scenarios, and Elixir for telemetry summaries
- the simulator now models stream-level CAN traffic, camera frame delivery, and GPS quality instead of only boolean faults
- `cereal` now defines shared playback schemas for `carState`, `controlsState`, `deviceState`, `livePose`, `modelV2`, and `roadCameraState`
- the simulator now emits deterministic encoded CAN frames and schema-level camera metadata for playback inspection
- the simulator now publishes source-shaped runtime messages onto the shared event bus, so scenarios expose actual per-service message traffic
- the runtime now supports persistent supervised daemon stubs with restart and dependency-loss modeling through a dedicated Zig SSE stream
- the runtime live path now ingests structured worker telemetry from supervised daemons and publishes typed `deviceState`, `carState`, `livePose`, `modelV2`, `roadCameraState`, and `controlsState` payloads instead of lifecycle hints only
- runtime worker telemetry is now driven by explicit Elixir service profiles instead of a single shared deterministic stub path
- Bun now serves a local dashboard that can switch between simulator replay and runtime-daemon live modes for risk state, control metrics, and per-service message inspection
- OpenSpec now tracks the production-readiness loop in-repo, and the repo exposes a local `production:verify` gate for the current simulator/runtime/operator baseline
- the generated ledger and hyperdata now summarize the Bun dashboard surface alongside the lower-level simulator traces
- the control path now supports replay analysis with risk scoring and sensor guardrails on top of the virtual hardware loop
- the runtime now includes process launch hooks and a supervised child-process demo for service startup
- the CLI and Bun tooling can report rewrite inventory, service inventory, runtime health, event streams, message buses, payload schemas, dashboard snapshots, and roadmap status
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
zig build run -- launch-plan
zig build run -- launch-demo
zig build run -- simulate
zig build run -- simulate-trace
zig build run -- playback
zig build run -- playback-trace
zig build run -- playback-schema
zig build run -- playback-schema-trace
zig build run -- message-bus
zig build run -- message-bus-trace
zig build run -- replay
zig build run -- replay-trace
zig build run -- dashboard-live-sse tools/scenarios/virtual_commute.csv 4
zig build run -- runtime-live-sse pandad
zig build run -- roadmap
bun install
bun run sim:export
bun run sim:run
bun run sim:telemetry
bun run sim:playback
bun run sim:playback-summary
bun run sim:schema
bun run sim:schema-summary
bun run sim:bus
bun run sim:bus-summary
bun run sim:dashboard
bun run sim:dashboard:snapshot
bun run sim:dashboard:summary
bun run production:verify
bun run ralph:loop
bun run runtime:launch-plan
bun run runtime:launch
bun run runtime:live
bun run replay:run
bun run replay:summary
bun run docs:sync
bun run spec:list
bun run spec:validate
bun run release:dry
```

## Commit And Release Flow

This repository uses conventional commits, Bun-based scripts, and semantic-release.

Use commit messages such as:

- `feat(runtime): add deterministic service manager`
- `fix(control): clamp braking output`
- `docs(progress): update subsystem tracker`
- `chore(release): 0.1.0 [skip ci]`

Release automation lives in:

- `.github/workflows/release.yml`
- `release.config.cjs`
- `commitlint.config.cjs`

## OpenSpec Loop

OpenSpec is now the canonical phase-planning loop for production readiness.

- `openspec/config.yaml` carries repo-specific context and artifact rules
- `openspec/changes/production-readiness-loop/` defines the active production-readiness phases, specs, design, and tasks
- `bun run spec:list` and `bun run spec:validate` expose the workflow through Bun
- `bun run production:verify` is the first execution gate from that plan, validating the current simulator/runtime/operator spine locally
- `bun run ralph:loop` gives you a repeatable local iteration loop over the OpenSpec and runtime verification paths
- `.github/workflows/ci.yml` and `.github/workflows/release.yml` now run the OpenSpec validation and production verification gate in GitHub Actions

## Auto-Documentation

The repository now maintains generated runtime metadata alongside hand-written docs:

- `bun run docs:sync` regenerates `docs/ledger.md` and `docs/hyperdata.json`
- the generated ledger captures current runtime overview, launch plan, simulator message-bus summaries, dashboard capability summaries, validation summaries, recent commits, and milestone tags
- the generated ledger now also captures the OpenSpec-driven production verification summary
- dashboard metadata now records both simulator and runtime live modes, their stream sources, the runtime typed topics, and the default runtime failure injection target
- the runtime daemon feed is still simulator-grade, but it now comes from worker process output rather than Zig-side placeholder metrics
- `readme.md` and `progress.md` remain hand-curated, but the generated docs are meant to verify that those summaries still match repository state

## Documentation

- [progress.md](progress.md): rewrite tracker and current milestone state
- [contributing.md](contributing.md): branch and commit expectations
- [docs/architecture.md](docs/architecture.md): current runtime design direction
- [docs/ledger.md](docs/ledger.md): generated repository ledger with runtime and git state
- [docs/hyperdata.json](docs/hyperdata.json): generated machine-readable repository snapshot
- [docs/source-map.md](docs/source-map.md): source fork to Zig module mapping
- [docs/roadmap.md](docs/roadmap.md): staged migration plan
- [openspec/config.yaml](openspec/config.yaml): OpenSpec workflow configuration and repo context
- [openspec/changes/production-readiness-loop/proposal.md](openspec/changes/production-readiness-loop/proposal.md): active production-readiness proposal
- [openspec/changes/production-readiness-loop/tasks.md](openspec/changes/production-readiness-loop/tasks.md): phased execution checklist for production readiness
- [tools/scenarios/virtual_commute.lisp](tools/scenarios/virtual_commute.lisp): Common Lisp scenario definition
- [tools/scenarios/virtual_commute.csv](tools/scenarios/virtual_commute.csv): generated stream-level simulator scenario
- [tools/elixir/service_profiles.exs](tools/elixir/service_profiles.exs): profile definitions for long-lived runtime service workers
- [tools/elixir/service_stub.exs](tools/elixir/service_stub.exs): Elixir child-process stub that now emits structured runtime telemetry for launch demos and daemon supervision
- [tools/elixir/telemetry_summary.exs](tools/elixir/telemetry_summary.exs): Elixir telemetry summarizer for simulator traces
- [tools/elixir/playback_summary.exs](tools/elixir/playback_summary.exs): Elixir playback summarizer for encoded frame traces
- [tools/elixir/message_bus_summary.exs](tools/elixir/message_bus_summary.exs): Elixir runtime message-bus summarizer for simulator service traffic
- [tools/elixir/schema_summary.exs](tools/elixir/schema_summary.exs): Elixir playback schema summarizer for source-shaped message traces
- [tools/elixir/replay_summary.exs](tools/elixir/replay_summary.exs): Elixir control replay summarizer
- [tools/bun/production_verify.ts](tools/bun/production_verify.ts): Bun production-readiness verifier over simulator, runtime, and operator paths
- [ralph-loop.sh](ralph-loop.sh): repeatable local OpenSpec/runtime verification loop
- [tools/bun/sim_dashboard.ts](tools/bun/sim_dashboard.ts): Bun server and snapshot exporter for simulator and runtime-daemon operator views
- [tools/dashboard/index.html](tools/dashboard/index.html): dashboard shell for scenario, runtime, risk, and message-bus inspection
- [tools/dashboard/dashboard.js](tools/dashboard/dashboard.js): dashboard client for tick selection and simulator/runtime live mode control
- [tools/dashboard/dashboard.css](tools/dashboard/dashboard.css): dashboard visual system for the simulator and runtime operator surface
- [tools/elixir/doc_sync.exs](tools/elixir/doc_sync.exs): Elixir-generated ledger and hyperdata sync

## Source Reference

- source fork: <https://github.com/stussysenik/openpilot>
- source base project: <https://github.com/commaai/openpilot>
