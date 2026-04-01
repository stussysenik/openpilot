## 1. Production Acceptance Loop

- [x] 1.1 Create a local `production:verify` command that runs the current simulator/runtime/operator checks and fails on missing runtime contracts.
- [x] 1.2 Surface the production verification summary in generated documentation and Bun scripts.
- [x] 1.3 Add CI wiring so the production verification loop becomes a required gate for release-facing changes.

## 2. Runtime Service Workers

- [x] 2.1 Replace the deterministic Elixir daemon stub telemetry with profile-driven long-lived service workers.
- [x] 2.2 Split worker behavior by service responsibility so `pandad`, `camerad`, `locationd`, `modeld`, and `selfdrived` own distinct runtime data paths.
- [ ] 2.3 Add runtime worker contract tests for failure, restart, and payload-shape regressions.

## 3. Runtime Transport Boundaries

- [ ] 3.1 Define a source-compatible serialization boundary for typed runtime payloads.
- [ ] 3.2 Bridge the current in-process runtime bus onto that transport boundary.
- [ ] 3.3 Feed the dashboard/runtime operator surface from the transport boundary instead of direct local assumptions.

## 4. Closed-Loop Virtual Vehicle

- [ ] 4.1 Replace scripted simulator speed and curvature progression with a vehicle state model driven by prior controls.
- [ ] 4.2 Feed controller output back into planner and runtime state so scenarios become closed-loop.
- [ ] 4.3 Add scenario regressions for override, braking spikes, degraded sensors, and recovery behavior.

## 5. Hardware And Safety Handoff

- [ ] 5.1 Define the minimum hardware bridge interfaces needed after the simulator/runtime loop is stable.
- [ ] 5.2 Document the separation between simulator production readiness and real-world safety validation.
