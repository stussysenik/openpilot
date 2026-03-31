# Contributing

## Branching

- keep `main` releasable
- land small vertical slices instead of large speculative ports
- update [progress.md](progress.md) whenever subsystem status changes

## Commit Format

The repository uses [Conventional Commits](https://www.conventionalcommits.org/).

Preferred examples:

- `feat(runtime): add process health snapshots`
- `feat(control): port longitudinal clamp logic`
- `fix(cereal): keep topic names stable`
- `docs(progress): update runtime milestone`
- `chore(ci): tighten release workflow`

## Local Checks

```bash
zig build
zig build test
bun install
bun run sim:dashboard:snapshot
bun run sim:dashboard:summary
bun run release:dry
```

## Release Notes

- `feat` triggers a minor release
- `fix` triggers a patch release
- `!` or `BREAKING CHANGE:` triggers a major release
- `docs`, `test`, and `chore` do not trigger version bumps unless marked breaking
