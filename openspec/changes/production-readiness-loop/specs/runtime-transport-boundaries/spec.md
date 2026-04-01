## ADDED Requirements

### Requirement: Typed runtime payloads SHALL cross a transport boundary

Runtime payloads SHALL be serializable and consumable across an explicit transport boundary instead of being limited to an in-process local bus.

#### Scenario: Runtime payloads are emitted on a transport-backed channel
- **WHEN** the runtime system publishes `carState`, `controlsState`, `deviceState`, `livePose`, `modelV2`, or `roadCameraState`
- **THEN** the payload SHALL be available through a transport-backed boundary with stable topic identity

### Requirement: Operator tooling SHALL consume transport-backed runtime payloads

The dashboard and operator surfaces SHALL be able to observe runtime payloads from the transport boundary without relying on simulator-local shortcuts.

#### Scenario: Runtime operator surface uses transport-backed data
- **WHEN** the runtime live operator surface is active
- **THEN** it SHALL render typed runtime topic updates from the transport boundary
