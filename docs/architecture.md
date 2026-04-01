# Architecture

## Goal

Rebuild the runtime spine of the referenced openpilot fork in Zig without pretending that every subsystem can be ported at once.

## Current Direction

### 1. Shared Core First

`common` and `cereal` move first because every runtime subsystem depends on them. The rewrite avoids spreading process management, configuration, and message contracts across multiple languages once the Zig runtime takes over.

### 2. Deterministic Runtime Supervision

`system/manager` is modeled as an explicit startup graph. That removes hidden shell and Python startup behavior and gives the rewrite one place to define:

- service dependencies
- critical vs non-critical daemons
- startup ordering
- health transitions and restart intent

### 3. Typed Event Publication

`cereal` now contains a small in-memory event bus plus shared playback schemas for the rewrite phase. It is not a replacement for openpilot's production messaging yet, but it is enough to make state transitions explicit while the runtime is still local and simulator-first.

The current bus is used to:

- publish supervisor transitions
- publish simulator-generated `carState`, `controlsState`, `deviceState`, `livePose`, `modelV2`, and `roadCameraState` messages per tick
- keep per-topic event counts without allocation-heavy plumbing
- expose a CLI-visible event stream for rewrite inspection

The schema layer is used to:

- define shared `carState`, `controlsState`, `deviceState`, `livePose`, `modelV2`, and `roadCameraState` playback contracts
- keep simulator playback and runtime bus publications aligned to one typed contract surface
- separate source-shaped messages from the lower-level encoded frame transport used for playback traces

The same supervision layer now also drives a persistent-daemon live path:

- child processes can stay resident instead of exiting immediately after a demo launch
- injected failures now exercise restart handling and dependency-loss propagation
- the dashboard can watch runtime health move through ready, degraded, failed, and recovered states without relying on the simulator path
- runtime ticks now merge structured worker telemetry from supervised daemons before publishing typed `deviceState`, `carState`, `livePose`, `modelV2`, `roadCameraState`, and `controlsState` payloads, so the operator view sees domain frames instead of lifecycle hints only

### 4. Virtual Hardware Before Real Hardware

Without a car or device harness, the rewrite is still meaningful if the simulated boundaries are honest. The repository now treats virtual hardware as a first-class development mode:

- Common Lisp defines scenario timelines
- Zig executes the virtual hardware and control loop
- Elixir summarizes machine-readable traces for operator-style inspection

This is not a substitute for hardware validation, but it is enough to verify dependency ordering, degraded-state behavior, recovery paths, and controller outputs.

The simulator has now moved one step closer to real hardware semantics:

- CAN is represented as traffic volume instead of only up/down state
- camera health is derived from frame delivery and latency
- GPS health is derived from satellite count and horizontal error
- control guardrails clamp planner intent when stream quality drops
- deterministic encoded CAN frames are emitted for `carState`, `modelV2`, `controlsState`, and `deviceState`
- schema-level `roadCameraState` playback now carries scene tag, resolution, lane confidence, and exposure metadata
- the virtual runtime now publishes those same schema snapshots onto the shared message bus so simulator runs expose actual service/topic traffic

### 5. Simulator-First Control

Vehicle control is introduced behind clear inputs and outputs. The first controller code in `src/openpilot/selfdrive/controller.zig` is intentionally small:

- planner output in
- actuator command out
- explicit clamps
- driver override short-circuit

That keeps the first safety boundary auditable before the rewrite touches hardware.

The next layer now exists as well: replay analysis over virtual hardware scenarios. That gives the rewrite a way to score:

- nominal vs caution vs intervention ticks
- braking spikes and jerk
- degraded runtime influence on control decisions
- stream-triggered guardrail activations
- override and recovery behavior

### 6. Documentation As Part Of The Runtime

`readme.md`, `progress.md`, and the files in `docs/` are part of the rewrite contract. Every ported subsystem should update both code and status tracking so the migration remains inspectable.

That now includes generated outputs as well:

- `docs/ledger.md` for human-readable runtime and git-state snapshots
- `docs/hyperdata.json` for machine-readable repository metadata
- `tools/elixir/doc_sync.exs` as the single command that refreshes both
- Bun as the default script runner for validation, release automation, and generated-doc sync
- `tools/bun/sim_dashboard.ts` and `tools/dashboard/` as the current operator surface over simulator ticks and runtime bus traffic, with Bun proxying both simulator replay SSE and persistent runtime-daemon SSE feeds and folding their metadata back into the generated ledger
- `openspec/` as the phase-planning system of record for production readiness, with `bun run production:verify` acting as the first executable gate from that plan
- `tools/elixir/service_profiles.exs` and `ralph-loop.sh` as the current service-worker profile source and local iteration loop for runtime phase work
