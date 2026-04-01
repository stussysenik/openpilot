# openpilot-zig Progress

Last updated: 2026-04-01

## Legend

- `planned`: identified but not implemented
- `scaffolded`: Zig module exists with tests and baseline interfaces
- `in-progress`: active porting work is underway
- `implemented`: functional replacement exists
- `validated`: tested against replay, simulator, or hardware criteria

## Snapshot

| Area | Status | Notes |
| --- | --- | --- |
| Repository bootstrap | validated | Zig workspace, docs, and release automation are present |
| `common` | scaffolded | configuration and shared runtime types exist |
| `cereal` | in-progress | typed message surface now includes an in-memory event bus, shared playback schema contracts, and runtime bus payload publication |
| `system/manager` | in-progress | service descriptors, health states, process launch hooks, and a persistent daemon supervision SSE path now ingest worker telemetry and publish typed runtime payloads |
| `system/hardware` | in-progress | virtual hardware simulator now models stream quality plus schema-backed CAN frame, road-camera playback, and per-service runtime message traffic |
| `selfdrive/control` | in-progress | replay analysis and risk scoring now run over virtual hardware scenarios with stream-based planner guardrails |
| `selfdrive/location` | planned | no localization pipeline yet |
| `selfdrive/model` | planned | no model integration yet |
| `selfdrive/monitoring` | planned | no driver monitoring pipeline yet |
| `tools/cli` | in-progress | reporting now includes runtime health, event inspection, process launch demos, runtime daemon live SSE, payload playback, schema inspection, runtime message-bus inspection, and simulation commands |
| `tools/bun` | in-progress | dashboard server, summary exporter, operator view, and production verification loop now cover simulator replay and runtime-daemon live feeds while rendering risks, control metrics, and typed per-service traffic |
| `tools/elixir` | in-progress | simulator, message-bus, playback, schema, replay, service stub, and doc-sync scripts exist without extra dependencies, and the runtime stub now emits structured daemon telemetry |
| `tools/lisp` | in-progress | scenario exporter and scenario definition exist for virtual runs |
| `openspec` | in-progress | OpenSpec now tracks the active production-readiness loop with proposal, design, specs, and execution tasks |

## Phase Tracker

| Phase | Exit criteria | Status |
| --- | --- | --- |
| Foundation | build, test, docs, semantic-release, subsystem inventory, and OpenSpec workflow bootstrap | validated |
| Runtime | service lifecycle, configuration, event publication, process launch hooks, virtual stream and payload modeling, daemon supervision live views, and a local production verification gate | in-progress |
| Vehicle control | planner inputs, controller outputs, replay tests | planned |
| Hardware bridge | CAN, camera, sensor, watchdog integrations | planned |
| Safety validation | simulator, log replay, hardware-in-loop checks | planned |

## Immediate Next Steps

1. Replace the deterministic Elixir daemon telemetry with longer-lived workers that own richer per-service behavior and timing.
2. Bridge the current runtime message bus from in-process simulation into source-compatible transport boundaries.
3. Replace the scripted simulator progression with a closed-loop vehicle model driven by prior controls.
4. Move `bun run production:verify` into CI and release-facing validation.
5. Keep generated ledger, hyperdata, and OpenSpec artifacts in sync with every runtime milestone.

## Decisions

- The rewrite is module-by-module, not a flag-day port.
- `common`, `cereal`, and `system/manager` are treated as prerequisites for all vehicle-facing work.
- Commit history is expected to stay conventional-commit compliant so semantic-release can infer versions.
- Bun is the default package manager and script runner for repository tooling.
- Generated docs in `docs/ledger.md` and `docs/hyperdata.json` should be refreshed whenever runtime behavior or milestone tags change.
- OpenSpec is now the canonical phase-planning loop for production readiness, while `readme.md` and `progress.md` remain the human-oriented overview.
