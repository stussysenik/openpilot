# Source Map

## Source Fork

- reference fork: <https://github.com/stussysenik/openpilot>
- upstream base: <https://github.com/commaai/openpilot>

## Initial Mapping

| Source path | Role in source fork | Zig rewrite target |
| --- | --- | --- |
| `common` | shared utilities, params, timing, helpers | `src/openpilot/common` |
| `cereal` | message schemas, runtime bus payloads, playback contracts, and service definitions | `src/openpilot/cereal` |
| `system/manager` | runtime supervision | `src/openpilot/system/manager.zig` |
| `system/process` | child process launch hooks | `src/openpilot/system/process.zig` |
| `system/hardware` | device abstractions, stream-quality simulator, schema-backed frame playback, and simulator message publication | `src/openpilot/system/hardware/virtual.zig` |
| `selfdrive/controls` | control logic | `src/openpilot/selfdrive/controller.zig` |
| `selfdrive/locationd` | localization | `src/openpilot/selfdrive` |
| `selfdrive/modeld` | model inference | `src/openpilot/selfdrive` |
| `selfdrive/monitoring` | driver monitoring | `src/openpilot/selfdrive` |
| `tools` | developer tooling, summaries, live simulator dashboard, Zig runtime SSE feed, and generated dashboard metadata | `src/openpilot/app.zig` |

## Porting Rule

Each source path should move only after its dependencies in `common`, `cereal`, and `system` are stable enough to support it. This avoids mixing translated code with missing runtime assumptions.

Generated repository metadata lives alongside the source map in:

- `docs/ledger.md`
- `docs/hyperdata.json`
