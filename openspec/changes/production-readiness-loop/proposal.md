## Why

The repository now has a believable simulator-first runtime, but it still lacks a single execution loop that says what "production-ready" means and how to iterate toward it. OpenSpec should become the system of record for that path so each phase is explicit, validated locally, and tied to executable gates instead of loose roadmap prose.

## What Changes

- Adopt OpenSpec as the canonical planning loop for the rewrite and add a production-readiness change that phases the work toward a production-grade simulator/runtime stack.
- Define capability specs for the four missing production-critical areas: local production acceptance, richer runtime service workers, transport-backed runtime boundaries, and closed-loop virtual vehicle behavior.
- Add a first production gate that can run locally and fail fast when simulator, runtime live SSE, dashboard metadata, or replay coverage regresses.
- Surface the production gate in repository tooling and generated documentation so progress is measurable in the same place as runtime and release metadata.

## Phase Order

1. Production acceptance loop
2. Runtime service workers
3. Runtime transport boundaries
4. Closed-loop virtual vehicle
5. Hardware and safety handoff

## Non-Goals

- Reaching real-vehicle deployment in this change
- Claiming safety validation or roadworthiness without hardware-in-loop evidence
- Replacing the existing simulator/runtime code paths in one flag-day rewrite

## Validation Criteria

- OpenSpec artifacts validate cleanly
- `bun run production:verify` exits successfully on the current repo state
- Generated docs can include the production verification summary without drift

## Capabilities

### New Capabilities

- `production-acceptance`: define and enforce a repeatable local production-readiness verification loop
- `runtime-service-workers`: replace placeholder daemon behavior with richer service-owned worker telemetry and lifecycle behavior
- `runtime-transport-boundaries`: bridge typed runtime payloads onto source-compatible transport boundaries instead of local-only in-process paths
- `closed-loop-virtual-vehicle`: evolve simulator state from prior control output so the autonomy loop is closed rather than scripted

### Modified Capabilities

- None

## Impact

- `openspec/config.yaml` and `openspec/changes/production-readiness-loop/**`
- Bun tooling in `tools/bun/`
- generated docs and runtime verification metadata
- package scripts and local developer workflow
