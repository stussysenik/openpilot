#!/usr/bin/env bun

import { basename, resolve } from "node:path";

type BusFrame = {
  sequence: number;
  timestampNs: number;
  serviceId: string;
  topic: string;
  state: string;
  payloadKind: string;
  payloadSummary: string;
  tickMs: number;
};

type SchemaTick = {
  tickMs: number;
  carSpeedMps: number;
  requestedSpeedMps: number;
  effectiveSpeedMps: number;
  canRxFrames: number;
  canTxFrames: number;
  canState: string;
  requestedCurvature: number;
  effectiveCurvature: number;
  laneConfidence: number;
  leadDistanceM: number;
  accelMps2: number;
  brakePercent: number;
  steeringTorque: number;
  driverOverride: boolean;
  guardrail: boolean;
  cameraWidth: number;
  cameraHeight: number;
  cameraState: string;
  gpsSatellites: number;
  gpsErrorM: number;
  gpsState: string;
  note: string;
};

type ReplayTick = {
  tickMs: number;
  risk: string;
  speedMps: number;
  targetSpeedMps: number;
  effectiveTargetSpeedMps: number;
  accelMps2: number;
  brakePercent: number;
  steeringTorque: number;
  jerkMps3: number;
  override: boolean;
  guardrail: boolean;
  canState: string;
  cameraState: string;
  gpsState: string;
  readyServices: number;
  degradedServices: number;
  failedServices: number;
  note: string;
};

type TickView = {
  tickMs: number;
  note: string;
  risk: string;
  canState: string;
  cameraState: string;
  gpsState: string;
  guardrail: boolean;
  override: boolean;
  requestedSpeedMps: number;
  effectiveSpeedMps: number;
  accelMps2: number;
  brakePercent: number;
  steeringTorque: number;
  laneConfidence: number;
  leadDistanceM: number;
  cameraWidth: number;
  cameraHeight: number;
  busFrameCount: number;
  publishedFrames: number;
  degradedServices: number;
  failedServices: number;
  serviceFrames: BusFrame[];
};

type SummaryValue = number | string | string[];

type DashboardData = {
  generatedAt: string;
  scenarioPath: string;
  scenarioName: string;
  busSummary: Record<string, SummaryValue>;
  schemaSummary: Record<string, SummaryValue>;
  replaySummary: Record<string, SummaryValue>;
  ticks: TickView[];
};

const repoRoot = resolve(import.meta.dir, "..", "..");
const assetRoot = resolve(import.meta.dir, "..", "dashboard");
const defaultScenario = "tools/scenarios/virtual_commute.csv";
const defaultPort = Number.parseInt(process.env.PORT ?? "3107", 10);
const configuredLiveSpeed = Number.parseFloat(process.env.LIVE_SPEED ?? "4");
const defaultLiveSpeed = Number.isFinite(configuredLiveSpeed) && configuredLiveSpeed > 0
  ? configuredLiveSpeed
  : 4;
const host = process.env.HOST ?? "127.0.0.1";

function usage(): string {
  return [
    "usage:",
    "  bun tools/bun/sim_dashboard.ts [scenario_path]",
    "  bun tools/bun/sim_dashboard.ts --snapshot [scenario_path]",
    "  bun tools/bun/sim_dashboard.ts --summary [scenario_path]",
    "",
    "env:",
    "  PORT=3107 HOST=127.0.0.1 LIVE_SPEED=4",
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

function parseBoolean(value: string): boolean {
  return value === "true" || value === "1";
}

function parseDelimitedTrace<T>(
  output: string,
  parseRow: (row: Record<string, string>) => T,
): T[] {
  const lines = output
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean);

  if (lines.length < 2) return [];

  const headers = lines[0].split("|");
  return lines.slice(1).map((line) => {
    const fields = line.split("|");
    const row: Record<string, string> = {};
    headers.forEach((header, index) => {
      row[header] = fields[index] ?? "";
    });
    return parseRow(row);
  });
}

function locateTickMs(timestampNs: number, tickMsList: number[]): number {
  const timestampMs = timestampNs / 1_000_000;
  let current = tickMsList[0] ?? 0;
  for (const tickMs of tickMsList) {
    if (timestampMs >= tickMs) {
      current = tickMs;
      continue;
    }
    break;
  }
  return current;
}

function latestFramesByService(frames: BusFrame[]): BusFrame[] {
  const latest = new Map<string, BusFrame>();
  for (const frame of frames) {
    latest.set(frame.serviceId, frame);
  }
  return [...latest.values()].sort((left, right) =>
    left.serviceId.localeCompare(right.serviceId),
  );
}

function summarizeBus(frames: BusFrame[]): Record<string, SummaryValue> {
  const services = [...new Set(frames.map((frame) => frame.serviceId))].sort();
  return {
    retained_frames: frames.length,
    lifecycle_frames: frames.filter((frame) => frame.payloadKind === "hint").length,
    schema_frames: frames.filter((frame) => frame.payloadKind !== "hint").length,
    car_state_frames: frames.filter((frame) => frame.topic === "carState").length,
    controls_state_frames: frames.filter((frame) => frame.topic === "controlsState").length,
    device_state_frames: frames.filter((frame) => frame.topic === "deviceState").length,
    live_pose_frames: frames.filter((frame) => frame.topic === "livePose").length,
    model_v2_frames: frames.filter((frame) => frame.topic === "modelV2").length,
    road_camera_state_frames: frames.filter((frame) => frame.topic === "roadCameraState").length,
    degraded_frames: frames.filter((frame) => frame.state === "degraded").length,
    failed_frames: frames.filter((frame) => frame.state === "failed").length,
    last_sequence: frames.at(-1)?.sequence ?? 0,
    services,
  };
}

function summarizeSchema(ticks: SchemaTick[]): Record<string, SummaryValue> {
  const speedDeltas = ticks.map((tick) =>
    Math.abs(tick.requestedSpeedMps - tick.effectiveSpeedMps),
  );
  const curvatureDeltas = ticks.map((tick) =>
    Math.abs(tick.requestedCurvature - tick.effectiveCurvature),
  );

  return {
    ticks: ticks.length,
    max_speed_guardrail_delta_mps: round(Math.max(...speedDeltas, 0)),
    max_curvature_guardrail_delta: round(Math.max(...curvatureDeltas, 0), 3),
    override_ticks: ticks.filter((tick) => tick.driverOverride).length,
    guardrail_ticks: ticks.filter((tick) => tick.guardrail).length,
    degraded_can_ticks: ticks.filter((tick) => tick.canState === "degraded").length,
    failed_device_ticks: ticks.filter((tick) =>
      [tick.canState, tick.cameraState, tick.gpsState].includes("failed"),
    ).length,
    min_lane_confidence: round(Math.min(...ticks.map((tick) => tick.laneConfidence))),
    min_camera_width: Math.min(...ticks.map((tick) => tick.cameraWidth)),
    max_gps_error_m: round(Math.max(...ticks.map((tick) => tick.gpsErrorM))),
    notable_notes: [...new Set(
      ticks
        .filter((tick) => tick.guardrail || tick.canState !== "nominal" || tick.cameraState !== "nominal" || tick.gpsState !== "nominal")
        .map((tick) => tick.note),
    )].sort(),
  };
}

function summarizeReplay(ticks: ReplayTick[]): Record<string, SummaryValue> {
  return {
    ticks: ticks.length,
    nominal_ticks: ticks.filter((tick) => tick.risk === "nominal").length,
    caution_ticks: ticks.filter((tick) => tick.risk === "caution").length,
    intervention_ticks: ticks.filter((tick) => tick.risk === "intervention").length,
    override_ticks: ticks.filter((tick) => tick.override).length,
    guardrail_ticks: ticks.filter((tick) => tick.guardrail).length,
    max_brake_percent: round(Math.max(...ticks.map((tick) => tick.brakePercent), 0)),
    max_abs_jerk_mps3: round(
      Math.max(...ticks.map((tick) => Math.abs(tick.jerkMps3)), 0),
    ),
    peak_failed_services: Math.max(...ticks.map((tick) => tick.failedServices), 0),
    notable_notes: [...new Set(
      ticks
        .filter((tick) => tick.risk !== "nominal" || tick.override)
        .map((tick) => tick.note),
    )].sort(),
  };
}

function round(value: number, digits = 2): number {
  const factor = 10 ** digits;
  return Math.round(value * factor) / factor;
}

function renderSummary(data: DashboardData): string {
  const peakBusFrames = Math.max(...data.ticks.map((tick) => tick.busFrameCount), 0);
  const peakDegradedServices = Math.max(...data.ticks.map((tick) => tick.degradedServices), 0);
  const peakFailedServices = Math.max(...data.ticks.map((tick) => tick.failedServices), 0);
  const riskStates = [...new Set(data.ticks.map((tick) => tick.risk))].sort();
  const notableNotes = [...new Set(
    data.ticks
      .filter((tick) => tick.risk !== "nominal" || tick.guardrail || tick.override)
      .map((tick) => tick.note),
  )].sort();

  const lines = [
    `scenario_name=${data.scenarioName}`,
    `ticks=${data.ticks.length}`,
    `published_frames=${data.busSummary.last_sequence ?? 0}`,
    `schema_frames=${data.busSummary.schema_frames ?? 0}`,
    `peak_tick_bus_frames=${peakBusFrames}`,
    `intervention_ticks=${data.replaySummary.intervention_ticks ?? 0}`,
    `guardrail_ticks=${data.schemaSummary.guardrail_ticks ?? 0}`,
    `override_ticks=${data.schemaSummary.override_ticks ?? 0}`,
    `peak_degraded_services=${peakDegradedServices}`,
    `peak_failed_services=${peakFailedServices}`,
    `risk_states=${riskStates.join(",")}`,
    `notable_notes=${notableNotes.join(",")}`,
    `streaming_operator_surface=true`,
    `live_speed_default=${round(defaultLiveSpeed, 1)}`,
  ];

  return lines.join("\n");
}

function buildDashboardData(scenarioPath: string): DashboardData {
  const schemaTrace = runCommand([
    "zig",
    "build",
    "run",
    "--",
    "playback-schema-trace",
    scenarioPath,
  ]);
  const replayTrace = runCommand([
    "zig",
    "build",
    "run",
    "--",
    "replay-trace",
    scenarioPath,
  ]);
  const messageBusTrace = runCommand([
    "zig",
    "build",
    "run",
    "--",
    "message-bus-trace",
    scenarioPath,
  ]);

  const schemaTicks = parseDelimitedTrace(schemaTrace, (row): SchemaTick => ({
    tickMs: Number(row.tick_ms),
    carSpeedMps: Number(row.car_speed_mps),
    requestedSpeedMps: Number(row.requested_speed_mps),
    effectiveSpeedMps: Number(row.effective_speed_mps),
    canRxFrames: Number(row.can_rx_frames),
    canTxFrames: Number(row.can_tx_frames),
    canState: row.can_state,
    requestedCurvature: Number(row.requested_curvature),
    effectiveCurvature: Number(row.effective_curvature),
    laneConfidence: Number(row.lane_confidence),
    leadDistanceM: Number(row.lead_distance_m),
    accelMps2: Number(row.accel_mps2),
    brakePercent: Number(row.brake_percent),
    steeringTorque: Number(row.steering_torque),
    driverOverride: parseBoolean(row.driver_override),
    guardrail: parseBoolean(row.guardrail),
    cameraWidth: Number(row.camera_width),
    cameraHeight: Number(row.camera_height),
    cameraState: row.camera_state,
    gpsSatellites: Number(row.gps_satellites),
    gpsErrorM: Number(row.gps_error_m),
    gpsState: row.gps_state,
    note: row.note,
  }));
  const replayTicks = parseDelimitedTrace(replayTrace, (row): ReplayTick => ({
    tickMs: Number(row.tick_ms),
    risk: row.risk,
    speedMps: Number(row.speed_mps),
    targetSpeedMps: Number(row.target_speed_mps),
    effectiveTargetSpeedMps: Number(row.effective_target_speed_mps),
    accelMps2: Number(row.accel_mps2),
    brakePercent: Number(row.brake_percent),
    steeringTorque: Number(row.steering_torque),
    jerkMps3: Number(row.jerk_mps3),
    override: parseBoolean(row.override),
    guardrail: parseBoolean(row.guardrail),
    canState: row.can_state,
    cameraState: row.camera_state,
    gpsState: row.gps_state,
    readyServices: Number(row.ready_services),
    degradedServices: Number(row.degraded_services),
    failedServices: Number(row.failed_services),
    note: row.note,
  }));

  const tickMsList = schemaTicks.map((tick) => tick.tickMs).sort((left, right) => left - right);
  const busFrames = parseDelimitedTrace(messageBusTrace, (row): BusFrame => {
    const timestampNs = Number(row.timestamp_ns);
    return {
      sequence: Number(row.sequence),
      timestampNs,
      serviceId: row.service_id,
      topic: row.topic,
      state: row.state,
      payloadKind: row.payload_kind,
      payloadSummary: row.payload_summary,
      tickMs: locateTickMs(timestampNs, tickMsList),
    };
  });

  const replayByTick = new Map(replayTicks.map((tick) => [tick.tickMs, tick]));
  const framesByTick = new Map<number, BusFrame[]>();
  for (const frame of busFrames) {
    const existing = framesByTick.get(frame.tickMs) ?? [];
    existing.push(frame);
    framesByTick.set(frame.tickMs, existing);
  }

  const ticks: TickView[] = schemaTicks.map((schemaTick) => {
    const replayTick = replayByTick.get(schemaTick.tickMs);
    const tickFrames = framesByTick.get(schemaTick.tickMs) ?? [];
    const frames = latestFramesByService(tickFrames);
    return {
      tickMs: schemaTick.tickMs,
      note: schemaTick.note,
      risk: replayTick?.risk ?? "unknown",
      canState: schemaTick.canState,
      cameraState: schemaTick.cameraState,
      gpsState: schemaTick.gpsState,
      guardrail: schemaTick.guardrail,
      override: schemaTick.driverOverride,
      requestedSpeedMps: schemaTick.requestedSpeedMps,
      effectiveSpeedMps: schemaTick.effectiveSpeedMps,
      accelMps2: schemaTick.accelMps2,
      brakePercent: schemaTick.brakePercent,
      steeringTorque: schemaTick.steeringTorque,
      laneConfidence: schemaTick.laneConfidence,
      leadDistanceM: schemaTick.leadDistanceM,
      cameraWidth: schemaTick.cameraWidth,
      cameraHeight: schemaTick.cameraHeight,
      busFrameCount: tickFrames.length,
      publishedFrames: tickFrames.reduce((max, frame) => Math.max(max, frame.sequence), 0),
      degradedServices: replayTick?.degradedServices ?? 0,
      failedServices: replayTick?.failedServices ?? 0,
      serviceFrames: frames,
    };
  });

  return {
    generatedAt: new Date().toISOString(),
    scenarioPath,
    scenarioName: basename(scenarioPath),
    busSummary: summarizeBus(busFrames),
    schemaSummary: summarizeSchema(schemaTicks),
    replaySummary: summarizeReplay(replayTicks),
    ticks,
  };
}

function jsonResponse(body: unknown, init: ResponseInit = {}): Response {
  return new Response(JSON.stringify(body, null, 2), {
    ...init,
    headers: {
      "content-type": "application/json; charset=utf-8",
      ...(init.headers ?? {}),
    },
  });
}

function encodeSse(event: string, data: unknown): Uint8Array {
  return new TextEncoder().encode(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);
}

function liveDelayMs(ticks: TickView[], index: number, speed: number): number {
  const current = ticks[index];
  const next = ticks[index + 1];
  if (!current || !next) return 140;
  const tickDelta = Math.max(next.tickMs - current.tickMs, 1);
  return Math.max(Math.round(tickDelta / speed), 90);
}

function liveResponse(data: DashboardData, speed: number): Response {
  let timer: ReturnType<typeof setTimeout> | null = null;
  let closed = false;

  const stream = new ReadableStream({
    start(controller) {
      const send = (event: string, payload: unknown) => {
        if (!closed) controller.enqueue(encodeSse(event, payload));
      };

      send("reset", {
        scenarioName: data.scenarioName,
        scenarioPath: data.scenarioPath,
        totalTicks: data.ticks.length,
        speed,
      });

      let index = 0;
      const emitNext = () => {
        if (closed) return;

        if (index >= data.ticks.length) {
          send("complete", {
            scenarioName: data.scenarioName,
            totalTicks: data.ticks.length,
            publishedFrames: data.busSummary.last_sequence ?? 0,
          });
          closed = true;
          controller.close();
          return;
        }

        send("tick", {
          index,
          totalTicks: data.ticks.length,
          tick: data.ticks[index],
        });

        timer = setTimeout(emitNext, liveDelayMs(data.ticks, index, speed));
        index += 1;
      };

      emitNext();
    },
    cancel() {
      closed = true;
      if (timer !== null) clearTimeout(timer);
    },
  });

  return new Response(stream, {
    headers: {
      "cache-control": "no-cache, no-transform",
      "content-type": "text/event-stream; charset=utf-8",
      connection: "keep-alive",
    },
  });
}

const args = process.argv.slice(2);
if (args.includes("--help")) {
  console.log(usage());
  process.exit(0);
}

const snapshotOnly = args.includes("--snapshot");
const summaryOnly = args.includes("--summary");
const scenarioPath = args.find((value) => !value.startsWith("--")) ?? defaultScenario;

let dashboardData = buildDashboardData(scenarioPath);

if (snapshotOnly) {
  console.log(JSON.stringify(dashboardData, null, 2));
  process.exit(0);
}

if (summaryOnly) {
  console.log(renderSummary(dashboardData));
  process.exit(0);
}

const server = Bun.serve({
  hostname: host,
  port: Number.isFinite(defaultPort) ? defaultPort : 3107,
  fetch(request) {
    const url = new URL(request.url);

    if (url.pathname === "/api/dashboard") {
      return jsonResponse(dashboardData);
    }

    if (url.pathname === "/api/live") {
      const requestedSpeed = Number.parseFloat(url.searchParams.get("speed") ?? `${defaultLiveSpeed}`);
      const speed = Number.isFinite(requestedSpeed) && requestedSpeed > 0
        ? requestedSpeed
        : defaultLiveSpeed;
      return liveResponse(dashboardData, speed);
    }

    if (url.pathname === "/api/refresh" && request.method === "POST") {
      dashboardData = buildDashboardData(scenarioPath);
      return jsonResponse(dashboardData);
    }

    if (url.pathname === "/" || url.pathname === "/index.html") {
      return new Response(Bun.file(resolve(assetRoot, "index.html")));
    }

    if (url.pathname === "/dashboard.js") {
      return new Response(Bun.file(resolve(assetRoot, "dashboard.js")), {
        headers: { "content-type": "application/javascript; charset=utf-8" },
      });
    }

    if (url.pathname === "/dashboard.css") {
      return new Response(Bun.file(resolve(assetRoot, "dashboard.css")), {
        headers: { "content-type": "text/css; charset=utf-8" },
      });
    }

    return new Response("not found", { status: 404 });
  },
});

console.log(`openpilot-zig simulator dashboard`);
console.log(`scenario: ${scenarioPath}`);
console.log(`url: http://${server.hostname}:${server.port}`);
