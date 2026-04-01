#!/usr/bin/env bun

import { mkdirSync, writeFileSync } from "node:fs";
import { basename, resolve } from "node:path";

type SummaryValue = boolean | number | string | string[];

const repoRoot = resolve(import.meta.dir, "..", "..");
const defaultScenario = "tools/scenarios/virtual_commute.csv";
const defaultFailService = process.env.RUNTIME_FAIL_SERVICE ?? "pandad";
const requiredRuntimeTopics = [
  "carState",
  "controlsState",
  "deviceState",
  "livePose",
  "modelV2",
  "roadCameraState",
];

function usage(): string {
  return [
    "usage:",
    "  bun tools/bun/production_verify.ts [scenario_path]",
    "",
    "env:",
    "  RUNTIME_FAIL_SERVICE=pandad",
  ].join("\n");
}

function runCommand(args: string[]): string {
  const proc = Bun.spawnSync(args, {
    cwd: repoRoot,
    stdout: "pipe",
    stderr: "pipe",
  });

  const stdout = Buffer.from(proc.stdout).toString("utf8");
  const stderr = Buffer.from(proc.stderr).toString("utf8");

  if (proc.exitCode !== 0) {
    throw new Error(`${args.join(" ")} failed\n${stderr || stdout}`);
  }

  return stdout.trim();
}

function parseSummary(output: string): Record<string, string> {
  return output
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean)
    .reduce<Record<string, string>>((acc, line) => {
      const [key, value] = line.split("=", 2);
      if (key && value !== undefined) acc[key] = value;
      return acc;
    }, {});
}

function parseList(summary: Record<string, string>, key: string): string[] {
  const value = summary[key];
  if (!value) return [];
  return value.split(",").map((entry) => entry.trim()).filter(Boolean);
}

function requireCondition(condition: unknown, message: string): asserts condition {
  if (!condition) {
    throw new Error(message);
  }
}

function summarizeReplayTrace(scenarioPath: string): Record<string, string> {
  const trace = runCommand(["zig", "build", "run", "--", "replay-trace", scenarioPath]);
  const tempDir = resolve(repoRoot, ".zig-cache", "production-verify");
  mkdirSync(tempDir, { recursive: true });

  const tracePath = resolve(tempDir, "replay-trace.txt");
  writeFileSync(tracePath, trace);

  return parseSummary(runCommand(["elixir", "tools/elixir/replay_summary.exs", tracePath]));
}

function summarizeRuntimeSse(output: string, failService: string): Record<string, SummaryValue> {
  requireCondition(output.includes("event: reset"), "runtime-live-sse missing reset event");
  requireCondition(output.includes("event: complete"), "runtime-live-sse missing complete event");
  requireCondition(
    output.includes(`${failService} daemon restarted pid=`),
    `runtime-live-sse missing restart event for ${failService}`,
  );

  const tickEvents = [...output.matchAll(/^event: tick$/gm)].length;
  requireCondition(tickEvents > 0, "runtime-live-sse emitted no tick events");

  const runtimeTopics = [...new Set(
    [...output.matchAll(/"topic":"([^"]+)"/g)].map((match) => match[1]),
  )].sort();

  const missingTopics = requiredRuntimeTopics.filter((topic) => !runtimeTopics.includes(topic));
  requireCondition(
    missingTopics.length === 0,
    `runtime-live-sse missing required topics: ${missingTopics.join(", ")}`,
  );

  const publishedFramesMatch = [...output.matchAll(/"publishedFrames":(\d+)/g)];
  const publishedFrames = publishedFramesMatch.length > 0
    ? Number.parseInt(publishedFramesMatch.at(-1)![1], 10)
    : 0;

  return {
    runtime_live_sse: true,
    runtime_reset_event: true,
    runtime_complete_event: true,
    runtime_restart_detected: true,
    runtime_tick_events: tickEvents,
    runtime_published_frames: publishedFrames,
    runtime_live_topics: runtimeTopics,
    fail_service: failService,
  };
}

function renderSummary(summary: Record<string, SummaryValue>): string {
  return Object.entries(summary)
    .sort(([left], [right]) => left.localeCompare(right))
    .map(([key, value]) => {
      const rendered = Array.isArray(value) ? value.join(",") : String(value);
      return `${key}=${rendered}`;
    })
    .join("\n");
}

function main(argv: string[]): void {
  if (argv.includes("--help") || argv.includes("-h")) {
    console.log(usage());
    return;
  }

  const scenarioPath = argv[0] ?? defaultScenario;
  const failService = defaultFailService;

  runCommand(["bun", "run", "sim:export"]);
  runCommand(["zig", "build", "test"]);

  const dashboardSummary = parseSummary(
    runCommand(["bun", "tools/bun/sim_dashboard.ts", "--summary", scenarioPath]),
  );
  const replaySummary = summarizeReplayTrace(scenarioPath);
  const runtimeSummary = summarizeRuntimeSse(
    runCommand(["zig", "build", "run", "--", "runtime-live-sse", failService]),
    failService,
  );

  const liveModes = parseList(dashboardSummary, "live_modes");
  requireCondition(liveModes.includes("simulator"), "dashboard summary missing simulator live mode");
  requireCondition(liveModes.includes("runtime"), "dashboard summary missing runtime live mode");
  requireCondition(
    dashboardSummary.runtime_live_payload_surface === "true",
    "dashboard summary missing runtime payload surface flag",
  );
  requireCondition(
    Number.parseInt(replaySummary.ticks ?? "0", 10) > 0,
    "replay summary reported zero ticks",
  );

  const summary: Record<string, SummaryValue> = {
    status: "pass",
    scenario_name: basename(scenarioPath),
    sim_export: true,
    zig_tests: true,
    dashboard_summary: true,
    replay_summary: true,
    live_modes: liveModes,
    runtime_live_payload_surface: true,
    runtime_guardrail_ticks: Number.parseInt(replaySummary.guardrail_ticks ?? "0", 10),
    runtime_intervention_ticks: Number.parseInt(replaySummary.intervention_ticks ?? "0", 10),
    runtime_replay_ticks: Number.parseInt(replaySummary.ticks ?? "0", 10),
    runtime_risk_states: parseList(dashboardSummary, "risk_states"),
    ...runtimeSummary,
  };

  console.log(renderSummary(summary));
}

main(process.argv.slice(2));
