#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
ralph-loop.sh - repeatable local verification loop for openpilot-zig

Usage:
  ./ralph-loop.sh [options]

Options:
  -n, --iterations N     Number of loop iterations to run (default: 1)
  -d, --delay SECONDS    Sleep between iterations (default: 0)
  -w, --workflow NAME    Workflow to run: runtime, sim, replay, full (default: runtime)
  -s, --scenario PATH    Scenario CSV to use (default: tools/scenarios/virtual_commute.csv)
  -q, --quiet            Reduce loop chatter
  --dry-run              Print commands without executing them
  -h, --help             Show this help text

Environment:
  RALPH_ITERATIONS
  RALPH_DELAY_SECONDS
  RALPH_WORKFLOW
  RALPH_SCENARIO
  RALPH_DRY_RUN
  RALPH_QUIET

Workflows:
  openspec bun run spec:list, bun run spec:validate
  runtime  bun run spec:validate plus bun tools/bun/production_verify.ts
  sim      bun run sim:telemetry
  replay   bun run replay:summary
  full     openspec plus runtime, docs sync, and bun run release:dry

Examples:
  ./ralph-loop.sh
  ./ralph-loop.sh --iterations 5 --delay 2
  RALPH_WORKFLOW=full ./ralph-loop.sh -n 3
  ./ralph-loop.sh --workflow replay --scenario tools/scenarios/virtual_commute.csv
EOF
}

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$script_dir"
cd "$repo_root"

iterations="${RALPH_ITERATIONS:-1}"
delay_seconds="${RALPH_DELAY_SECONDS:-0}"
workflow="${RALPH_WORKFLOW:-runtime}"
scenario="${RALPH_SCENARIO:-tools/scenarios/virtual_commute.csv}"
dry_run="${RALPH_DRY_RUN:-0}"
quiet="${RALPH_QUIET:-0}"

run_step() {
  local label="$1"
  shift

  if [[ "$dry_run" == "1" ]]; then
    printf '[ralph] dry-run: %s\n' "$label"
    printf '         '
    printf '%q ' "$@"
    printf '\n'
    return 0
  fi

  if [[ "$quiet" != "1" ]]; then
    printf '[ralph] %s\n' "$label"
  fi

  "$@"
}

run_pipe() {
  local label="$1"
  local pipeline="$2"

  if [[ "$dry_run" == "1" ]]; then
    printf '[ralph] dry-run: %s\n' "$label"
    printf '         %s\n' "$pipeline"
    return 0
  fi

  if [[ "$quiet" != "1" ]]; then
    printf '[ralph] %s\n' "$label"
  fi

  bash -o pipefail -lc "$pipeline"
}

run_runtime_workflow() {
  run_step "bun run spec:validate" bun run spec:validate
  run_step "bun tools/bun/production_verify.ts" bun tools/bun/production_verify.ts "$scenario"
}

run_openspec_workflow() {
  run_step "bun run spec:list" bun run spec:list
  run_step "bun run spec:validate" bun run spec:validate
}

run_sim_workflow() {
  run_step "bun run sim:telemetry" bun run sim:telemetry
}

run_replay_workflow() {
  run_step "bun run replay:summary" bun run replay:summary
}

run_full_workflow() {
  run_openspec_workflow
  run_runtime_workflow
  run_step "bun run docs:sync" bun run docs:sync
  run_step "bun run release:dry" bun run release:dry
}

workflow_runner() {
  case "$workflow" in
    openspec) run_openspec_workflow ;;
    runtime) run_runtime_workflow ;;
    sim) run_sim_workflow ;;
    replay) run_replay_workflow ;;
    full) run_full_workflow ;;
    *)
      printf 'unknown workflow: %s\n\n' "$workflow" >&2
      usage >&2
      exit 64
      ;;
  esac
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--iterations)
      if [[ $# -lt 2 ]]; then
        printf 'missing value for %s\n\n' "$1" >&2
        usage >&2
        exit 64
      fi
      iterations="${2:-}"
      shift 2
      ;;
    -d|--delay)
      if [[ $# -lt 2 ]]; then
        printf 'missing value for %s\n\n' "$1" >&2
        usage >&2
        exit 64
      fi
      delay_seconds="${2:-}"
      shift 2
      ;;
    -w|--workflow)
      if [[ $# -lt 2 ]]; then
        printf 'missing value for %s\n\n' "$1" >&2
        usage >&2
        exit 64
      fi
      workflow="${2:-}"
      shift 2
      ;;
    -s|--scenario)
      if [[ $# -lt 2 ]]; then
        printf 'missing value for %s\n\n' "$1" >&2
        usage >&2
        exit 64
      fi
      scenario="${2:-}"
      shift 2
      ;;
    -q|--quiet)
      quiet=1
      shift
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'unknown option: %s\n\n' "$1" >&2
      usage >&2
      exit 64
      ;;
  esac
done

if ! [[ "$iterations" =~ ^[0-9]+$ ]] || [[ "$iterations" -lt 1 ]]; then
  printf 'iterations must be a positive integer, got: %s\n' "$iterations" >&2
  exit 64
fi

if ! [[ "$delay_seconds" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
  printf 'delay must be a non-negative number, got: %s\n' "$delay_seconds" >&2
  exit 64
fi

iteration=1
while [[ "$iteration" -le "$iterations" ]]; do
  if [[ "$quiet" != "1" ]]; then
    printf '\n[ralph] iteration %d/%d using %s workflow\n' "$iteration" "$iterations" "$workflow"
  fi

  workflow_runner

  if [[ "$iteration" -lt "$iterations" && "$delay_seconds" != "0" ]]; then
    sleep "$delay_seconds"
  fi

  iteration=$((iteration + 1))
done

if [[ "$quiet" != "1" ]]; then
  printf '\n[ralph] completed %d iteration(s)\n' "$iterations"
fi
