# Roadmap

## Phase 1: Foundation

- keep the Zig workspace building cleanly
- maintain source inventory and rewrite status
- keep conventional commits and semantic-release enforced
- keep OpenSpec change artifacts aligned with the active production-readiness loop

## Phase 2: Runtime

- replace the current deterministic worker stub telemetry with longer-lived service workers and source-compatible transport boundaries
- persist service health states and restart policy decisions across supervised daemon restarts
- bridge the current typed message bus and playback schemas to source-compatible messaging boundaries
- bridge the persistent runtime SSE operator surface into runtime transport boundaries beyond local hints
- keep `bun run production:verify` green as the runtime surface evolves

## Phase 3: Control Path

- port replay-safe control logic
- replace scripted simulator progression with a closed-loop vehicle model
- define validation fixtures around braking, steering, override, and intervention cases

## Phase 4: Hardware

- add CAN transport bindings
- design camera and sensor interfaces
- isolate platform-specific behavior behind narrow modules

## Phase 5: Validation

- replay existing logs through Zig services
- add simulator acceptance checks
- document hardware-in-loop requirements before vehicle testing
