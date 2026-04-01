## ADDED Requirements

### Requirement: Repository SHALL expose a local production verification loop

The repository SHALL provide a single local command that verifies the current simulator-first production readiness baseline across scenario export, runtime tests, replay/operator summaries, and runtime live SSE behavior.

#### Scenario: Verification succeeds on a healthy repository state
- **WHEN** a developer runs the production verification command on a healthy checkout
- **THEN** the command SHALL execute the configured checks and exit with status code `0`

#### Scenario: Verification fails on missing runtime contracts
- **WHEN** the runtime live SSE path is missing reset, tick, complete, restart, or required typed runtime topics
- **THEN** the production verification command SHALL exit with a non-zero status and describe the missing contract

### Requirement: Production verification SHALL emit machine-readable summary output

The production verification command SHALL emit machine-readable summary lines that can be consumed by generated repository documentation and future CI automation.

#### Scenario: Summary includes runtime and operator readiness fields
- **WHEN** the production verification command completes successfully
- **THEN** it SHALL emit summary fields for runtime live topic coverage, replay/dashboard coverage, and overall pass status

### Requirement: Generated docs SHALL include production verification results

The generated ledger and hyperdata outputs SHALL include the most recent production verification summary.

#### Scenario: Docs sync records verification status
- **WHEN** `bun run docs:sync` is executed
- **THEN** the generated docs SHALL include the production verification section and its summary values
