# openpilot-zig Progress

Last updated: 2026-03-31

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
| `cereal` | in-progress | typed message surface now includes an in-memory event bus |
| `system/manager` | in-progress | service descriptors, health states, and event publication exist |
| `selfdrive/control` | scaffolded | simulator-first actuator control skeleton exists |
| `system/hardware` | planned | hardware abstraction still missing |
| `selfdrive/location` | planned | no localization pipeline yet |
| `selfdrive/model` | planned | no model integration yet |
| `selfdrive/monitoring` | planned | no driver monitoring pipeline yet |
| `tools/cli` | in-progress | reporting now includes runtime health and event inspection |

## Phase Tracker

| Phase | Exit criteria | Status |
| --- | --- | --- |
| Foundation | build, test, docs, semantic-release, subsystem inventory | validated |
| Runtime | service lifecycle, configuration, event publication | in-progress |
| Vehicle control | planner inputs, controller outputs, replay tests | planned |
| Hardware bridge | CAN, camera, sensor, watchdog integrations | planned |
| Safety validation | simulator, log replay, hardware-in-loop checks | planned |

## Immediate Next Steps

1. Replace the demo supervisor with real process execution and restart policy hooks.
2. Port a replay-friendly control loop from `selfdrive/controls` into Zig.
3. Add source compatibility notes for `system/hardware` and `pandad`.
4. Start recording replay and simulator validation criteria for each subsystem.
5. Define hardware-facing transport boundaries for CAN and camera ingestion.

## Decisions

- The rewrite is module-by-module, not a flag-day port.
- `common`, `cereal`, and `system/manager` are treated as prerequisites for all vehicle-facing work.
- Commit history is expected to stay conventional-commit compliant so semantic-release can infer versions.
