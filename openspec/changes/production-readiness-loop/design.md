## Context

The rewrite already has enough runtime surface to look convincing: Zig supervision, typed runtime payloads, simulator traces, replay analysis, and a Bun dashboard over simulator and runtime SSE. The gap is that these pieces are still optimized for milestone demos. Production progress is documented across `readme.md`, `progress.md`, and `docs/`, but there is no single spec-driven execution loop that turns "production readiness" into a sequence of validated capabilities.

The immediate constraint is still no hardware. That means the next steps must prioritize simulator-first honesty: repeatable local gates, richer service worker behavior, transport boundaries that stop being simulator-local, and a closed-loop virtual vehicle model. The repository also already relies on semantic commits, generated ledger/hyperdata outputs, and a Bun-first toolchain, so the new loop should fit that workflow instead of adding a parallel process.

## Goals / Non-Goals

**Goals:**

- Use OpenSpec as the system of record for the rewrite path from simulator-grade runtime to production-oriented simulator/runtime behavior.
- Break production readiness into executable capabilities with clear ordering and local validation gates.
- Implement the first leverage-heavy slice now: a production verification command that exercises the current simulator/runtime/dashboard spine and reports machine-readable results.
- Surface production verification in the same generated documentation flow that already records runtime and milestone state.

**Non-Goals:**

- Achieving hardware integration, CAN I/O, or road-safe autonomy in this slice
- Replacing all existing hand-written roadmap docs with OpenSpec-generated content
- Treating the current deterministic worker telemetry as finished service behavior

## Decisions

### 1. Make OpenSpec the planning system of record, not a parallel note-taking system

The repository now has `openspec/config.yaml`, a production-readiness change, concrete capability specs, and an execution task list. This is better than extending `progress.md` alone because OpenSpec gives explicit artifact validation and a repeatable change lifecycle. The trade-off is extra files, but that is acceptable because the rewrite already values explicit tracking over minimal paperwork.

Alternative considered: keep phases only in `docs/roadmap.md`. Rejected because it does not create executable artifact dependencies or a change-level validation loop.

### 2. Start with a production verification gate before richer runtime implementation

The first implemented slice is a local `production:verify` command. It runs the paths that define the current quality bar: Lisp scenario export, Zig tests, dashboard summary generation, replay summary generation, and runtime daemon SSE validation. This shortens every later iteration because worker, transport, and closed-loop changes can all target the same gate.

Alternative considered: start by replacing deterministic workers immediately. Rejected because it would increase realism without establishing the gate that proves regressions.

### 3. Validate runtime readiness via observable contracts, not internal assumptions

The production verification gate checks externally visible behavior: reset/tick/complete runtime SSE events, failure/restart visibility, topic coverage for typed payloads, and dashboard metadata that confirms runtime live modes and payload surface. This keeps the gate aligned with what an operator or future CI pipeline will actually consume.

Alternative considered: only run `zig build test`. Rejected because unit tests alone do not guarantee the stitched simulator/runtime/dashboard path still works.

### 4. Keep generated docs as the public ledger for OpenSpec execution status

`docs/ledger.md` and `docs/hyperdata.json` will include the production verification summary, so OpenSpec planning and executable validation stay connected. This preserves the current repository habit of using generated docs as the integrity check between code and narrative docs.

Alternative considered: keep verification output ephemeral. Rejected because production-readiness progress should be inspectable in-repo.

## Risks / Trade-offs

- [Risk] The production verification command duplicates some commands already run by `doc_sync`. → Mitigation: make the verifier the single summary-producing command and let `doc_sync` consume that output instead of re-encoding the same checks ad hoc over time.
- [Risk] OpenSpec planning could drift from the existing hand-written roadmap. → Mitigation: update `readme.md`, `progress.md`, and `docs/roadmap.md` in the same slice whenever phase state changes.
- [Risk] Passing local gates may create false confidence about real-world readiness. → Mitigation: keep the specs explicit that this is simulator/runtime production readiness, not vehicle-safety validation.

## Migration Plan

1. Initialize OpenSpec and add project-specific context/rules.
2. Create the production-readiness change and define capabilities/specs/tasks.
3. Implement and wire the first production verification gate into tooling and generated docs.
4. Execute later phases as smaller slices under this change until the capabilities are complete, or split them into follow-on changes if the change becomes too broad.
5. Archive the change only after the capability specs have corresponding implementation and validation coverage.

## Open Questions

- Should runtime transport boundaries target a file/socket protocol first or a source-compatible broker abstraction first?
- When richer service workers land, should they stay in Elixir for fast iteration or move into Zig for tighter runtime parity?
- Should the closed-loop vehicle model remain lightweight and deterministic, or should it target integration with an external simulator once the local loop is stable?
