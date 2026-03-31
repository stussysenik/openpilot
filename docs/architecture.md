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
- future health reporting

### 3. Simulator-First Control

Vehicle control is introduced behind clear inputs and outputs. The first controller code in `src/openpilot/selfdrive/controller.zig` is intentionally small:

- planner output in
- actuator command out
- explicit clamps
- driver override short-circuit

That keeps the first safety boundary auditable before the rewrite touches hardware.

### 4. Documentation As Part Of The Runtime

`readme.md`, `progress.md`, and the files in `docs/` are part of the rewrite contract. Every ported subsystem should update both code and status tracking so the migration remains inspectable.
