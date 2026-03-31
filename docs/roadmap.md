# Roadmap

## Phase 1: Foundation

- keep the Zig workspace building cleanly
- maintain source inventory and rewrite status
- keep conventional commits and semantic-release enforced

## Phase 2: Runtime

- replace the demo supervisor with real process descriptors and execution hooks
- turn the current short-lived launch demo into persistent supervision with restart loops
- persist service health states and restart policy decisions
- bridge the current typed message bus and playback schemas to source-compatible messaging boundaries
- layer a richer simulator operator surface on top of the runtime message bus so scenarios are inspectable without reading raw traces

## Phase 3: Control Path

- port replay-safe control logic
- keep interfaces simulator-friendly
- define validation fixtures around braking, steering, override, and intervention cases

## Phase 4: Hardware

- add CAN transport bindings
- design camera and sensor interfaces
- isolate platform-specific behavior behind narrow modules

## Phase 5: Validation

- replay existing logs through Zig services
- add simulator acceptance checks
- document hardware-in-loop requirements before vehicle testing
