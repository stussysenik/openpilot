## ADDED Requirements

### Requirement: Virtual vehicle state SHALL evolve from prior control output

The simulator SHALL update vehicle state from previous actuator commands and vehicle dynamics rather than following a fully scripted speed and curvature track.

#### Scenario: Controller output changes the next vehicle state
- **WHEN** the controller emits braking, acceleration, or steering commands
- **THEN** subsequent simulator ticks SHALL reflect those commands in vehicle state evolution

### Requirement: Closed-loop scenarios SHALL preserve fault and override coverage

Moving to a closed-loop vehicle model SHALL not remove degraded-sensor, override, failure, and recovery coverage from the current scenarios.

#### Scenario: Closed-loop scenario includes intervention cases
- **WHEN** a closed-loop scenario is replayed
- **THEN** the scenario SHALL still support guardrail activation, driver override, daemon failure, and recovery validation
