## ADDED Requirements

### Requirement: Runtime services SHALL publish service-owned worker telemetry

Persistent runtime workers SHALL publish structured telemetry that reflects the owning service contract rather than a single shared placeholder metric set.

#### Scenario: Service worker telemetry is distinguishable by domain
- **WHEN** runtime workers for `pandad`, `camerad`, `locationd`, `modeld`, and `selfdrived` are active
- **THEN** each worker SHALL emit structured fields that are specific to its runtime responsibility

### Requirement: Supervisor live output SHALL preserve worker-origin runtime data through failure and recovery

The runtime supervisor SHALL surface worker-origin telemetry during startup, steady state, failure, and restart transitions.

#### Scenario: Worker-origin telemetry survives a restart cycle
- **WHEN** a supervised daemon fails and is restarted
- **THEN** the runtime live stream SHALL resume publishing typed payloads backed by worker-origin telemetry for the restarted service
