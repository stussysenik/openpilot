const state = {
  data: null,
  selectedTick: 0,
  playing: false,
  streaming: false,
  liveComplete: false,
  liveTicks: [],
  liveMeta: null,
  liveMode: "simulator",
  liveSource: null,
};

const summaryGrid = document.querySelector("#summary-grid");
const timelineList = document.querySelector("#timeline-list");
const detailTitle = document.querySelector("#detail-title");
const detailOverview = document.querySelector("#detail-overview");
const serviceGrid = document.querySelector("#service-grid");
const refreshButton = document.querySelector("#refresh-button");
const playButton = document.querySelector("#play-button");
const liveButton = document.querySelector("#live-button");
const liveModeButtons = [...document.querySelectorAll("[data-live-mode]")];
const liveStatus = document.querySelector("#live-status");

let playTimer = null;

const compactNumber = new Intl.NumberFormat("en-US", {
  maximumFractionDigits: 2,
});

refreshButton.addEventListener("click", async () => {
  stopLiveRun();
  resetLiveState();
  refreshButton.disabled = true;
  refreshButton.textContent = "Refreshing...";

  try {
    const response = await fetch("/api/refresh", { method: "POST" });
    state.data = await response.json();
    state.selectedTick = Math.min(state.selectedTick, state.data.ticks.length - 1);
    render();
  } finally {
    refreshButton.disabled = false;
    refreshButton.textContent = "Refresh Snapshot";
  }
});

playButton.addEventListener("click", () => {
  if (state.streaming) return;
  state.playing = !state.playing;
  syncPlayback();
});

liveButton.addEventListener("click", () => {
  if (state.streaming) {
    stopLiveRun("Live run stopped", "idle");
    render();
    return;
  }

  startLiveRun();
});

liveModeButtons.forEach((button) => {
  button.addEventListener("click", () => {
    if (state.streaming) return;
    state.liveMode = button.dataset.liveMode;
    render();
  });
});

function chipClass(value) {
  switch (value) {
    case "nominal":
      return "nominal";
    case "caution":
    case "degraded":
      return "caution";
    case "intervention":
    case "failed":
      return "intervention";
    default:
      return "meta";
  }
}

function card(label, value, meta) {
  return `
    <article class="summary-card">
      <p class="summary-label">${label}</p>
      <p class="summary-value">${value}</p>
      <p class="summary-meta">${meta}</p>
    </article>
  `;
}

function visibleTicks() {
  if (state.streaming || state.liveComplete || state.liveTicks.length > 0) {
    return state.liveTicks;
  }

  return state.data?.ticks ?? [];
}

function resetLiveState() {
  state.liveTicks = [];
  state.liveComplete = false;
  state.liveMeta = null;
}

function setLiveStatus(text, tone) {
  liveStatus.textContent = text;
  liveStatus.className = `live-status ${tone}`;
}

function stopLiveRun(status = "Snapshot ready", tone = "idle") {
  if (state.liveSource) {
    state.liveSource.close();
    state.liveSource = null;
  }

  state.streaming = false;
  setLiveStatus(status, tone);
}

function startLiveRun() {
  stopLiveRun();
  state.playing = false;
  resetLiveState();
  state.streaming = true;
  state.selectedTick = 0;
  setLiveStatus(`${liveLabel(state.liveMode)} connecting`, "live");
  render();

  const params = new URLSearchParams({ source: state.liveMode });
  const source = new EventSource(`/api/live?${params.toString()}`);
  state.liveSource = source;

  source.addEventListener("reset", (event) => {
    const payload = JSON.parse(event.data);
    resetLiveState();
    state.liveMeta = payload;
    state.liveMode = payload.source === "runtimeDaemonSupervisor" ? "runtime" : "simulator";
    state.streaming = true;
    const speedMeta = typeof payload.speed === "number" ? ` at ${payload.speed}x` : "";
    setLiveStatus(`${liveLabel(state.liveMode)} ${payload.totalTicks} ticks${speedMeta}`, "live");
    render();
  });

  source.addEventListener("tick", (event) => {
    const payload = JSON.parse(event.data);
    state.liveTicks = [...state.liveTicks, payload.tick];
    state.selectedTick = state.liveTicks.length - 1;
    setLiveStatus(`Live ${payload.index + 1}/${payload.totalTicks} · ${payload.tick.note}`, "live");
    render();
  });

  source.addEventListener("complete", (event) => {
    const payload = JSON.parse(event.data);
    state.liveComplete = true;
    state.streaming = false;
    if (state.liveSource === source) {
      state.liveSource.close();
      state.liveSource = null;
    }
    setLiveStatus(`${liveLabel(state.liveMode)} complete · ${payload.totalTicks} ticks`, "complete");
    render();
  });

  source.onerror = () => {
    if (!state.streaming) return;
    state.streaming = false;
    if (state.liveSource === source) {
      state.liveSource.close();
      state.liveSource = null;
    }
    setLiveStatus("Live stream unavailable", "error");
    render();
  };
}

function syncPlayback() {
  const ticks = visibleTicks();
  playButton.disabled = state.streaming || ticks.length < 2;
  liveButton.textContent = state.streaming ? `Stop ${liveLabel(state.liveMode)}` : `Start ${liveLabel(state.liveMode)}`;
  liveModeButtons.forEach((button) => {
    const active = button.dataset.liveMode === state.liveMode;
    button.setAttribute("aria-pressed", `${active}`);
    button.disabled = state.streaming;
  });

  if (state.streaming && state.playing) {
    state.playing = false;
  }

  if (state.playing) {
    playButton.textContent = "Pause Snapshot";

    if (playTimer === null) {
      playTimer = window.setInterval(() => {
        if (ticks.length === 0) return;
        state.selectedTick = (state.selectedTick + 1) % ticks.length;
        renderTimeline();
        renderDetail();
      }, 1000);
    }

    return;
  }

  playButton.textContent = "Play Snapshot";

  if (playTimer !== null) {
    window.clearInterval(playTimer);
    playTimer = null;
  }
}

function metric(label, value, meta) {
  return `
    <article class="metric-card">
      <p class="metric-label">${label}</p>
      <p class="metric-value">${value}</p>
      <p class="metric-meta">${meta}</p>
    </article>
  `;
}

function renderSummary() {
  const ticks = visibleTicks();
  const { busSummary, schemaSummary, replaySummary, scenarioName, generatedAt } = state.data;

  if (state.streaming || state.liveComplete || state.liveTicks.length > 0) {
    const liveMode = state.liveMeta?.source === "runtimeDaemonSupervisor" ? "runtime" : state.liveMode;
    const liveScenarioName = state.liveMeta?.scenarioName ?? scenarioName;
    const liveTotalTicks = state.liveMeta?.totalTicks ?? state.data.ticks.length;
    const lastTick = ticks.at(-1);
    const interventionTicks = ticks.filter((tick) => tick.risk === "intervention").length;
    const cautionTicks = ticks.filter((tick) => tick.risk === "caution").length;
    const nominalTicks = ticks.filter((tick) => tick.risk === "nominal").length;
    const guardrailTicks = ticks.filter((tick) => tick.guardrail).length;
    const failedTicks = ticks.filter((tick) =>
      tick.canState === "failed" || tick.cameraState === "failed" || tick.gpsState === "failed",
    ).length;

    summaryGrid.innerHTML = [
      card("Scenario", liveScenarioName, `${ticks.length}/${liveTotalTicks} ticks · ${state.streaming ? liveLabel(liveMode) : `${liveLabel(liveMode)} replay`}`),
      card("Published Frames", compactNumber.format(lastTick?.publishedFrames ?? 0), `${compactNumber.format(lastTick?.busFrameCount ?? 0)} frames on current tick`),
      card("Risk Ticks", compactNumber.format(interventionTicks), `${compactNumber.format(cautionTicks)} caution, ${compactNumber.format(nominalTicks)} nominal`),
      card("Guardrails", compactNumber.format(guardrailTicks), `${compactNumber.format(failedTicks)} failed-device ticks seen`),
    ].join("");
    return;
  }

  summaryGrid.innerHTML = [
    card("Scenario", scenarioName, `snapshot ${new Date(generatedAt).toLocaleString()}`),
    card("Published Frames", compactNumber.format(busSummary.last_sequence), `${compactNumber.format(busSummary.schema_frames)} schema, ${compactNumber.format(busSummary.lifecycle_frames)} lifecycle`),
    card("Risk Ticks", compactNumber.format(replaySummary.intervention_ticks), `${compactNumber.format(replaySummary.caution_ticks)} caution, ${compactNumber.format(replaySummary.nominal_ticks)} nominal`),
    card("Guardrails", compactNumber.format(schemaSummary.guardrail_ticks), `${compactNumber.format(schemaSummary.failed_device_ticks)} failed-device ticks`),
  ].join("");
}

function renderTimeline() {
  const ticks = visibleTicks();

  if (ticks.length === 0) {
    timelineList.innerHTML = `<p class="empty-state">${state.streaming ? "Waiting for live ticks..." : "No ticks available."}</p>`;
    return;
  }

  timelineList.innerHTML = ticks
    .map((tick, index) => {
      const pressed = index === state.selectedTick;
      return `
        <button class="tick-card" data-index="${index}" aria-pressed="${pressed}">
          <div class="tick-topline">
            <span class="tick-title">t+${tick.tickMs} ms</span>
            <span class="chip ${chipClass(tick.risk)}">${tick.risk}</span>
          </div>
          <p class="tick-note">${tick.note}</p>
          <div class="chip-row">
            <span class="chip ${chipClass(tick.canState)}">can ${tick.canState}</span>
            <span class="chip ${chipClass(tick.cameraState)}">camera ${tick.cameraState}</span>
            <span class="chip ${chipClass(tick.gpsState)}">gps ${tick.gpsState}</span>
            <span class="chip meta">${tick.busFrameCount} frames</span>
          </div>
        </button>
      `;
    })
    .join("");

  timelineList.querySelectorAll(".tick-card").forEach((button) => {
    button.addEventListener("click", () => {
      state.selectedTick = Number(button.dataset.index);
      renderTimeline();
      renderDetail();
    });
  });
}

function renderDetail() {
  const ticks = visibleTicks();
  if (ticks.length === 0) {
    detailTitle.textContent = state.streaming ? "Waiting for live data" : "No tick selected";
    detailOverview.innerHTML = `<p class="empty-state">Start the live run or select a snapshot tick.</p>`;
    serviceGrid.innerHTML = "";
    return;
  }

  state.selectedTick = Math.min(state.selectedTick, ticks.length - 1);
  const tick = ticks[state.selectedTick];
  detailTitle.textContent = `Tick ${tick.tickMs} ms · ${tick.note}`;

  detailOverview.innerHTML = [
    metric(
      "Speed Plan",
      `${compactNumber.format(tick.requestedSpeedMps)} → ${compactNumber.format(tick.effectiveSpeedMps)} m/s`,
      `accel ${compactNumber.format(tick.accelMps2)} · brake ${compactNumber.format(tick.brakePercent)}%`,
    ),
    metric(
      "Perception",
      `${compactNumber.format(tick.laneConfidence)} lane`,
      `${compactNumber.format(tick.leadDistanceM)} m lead · ${tick.cameraWidth}x${tick.cameraHeight}`,
    ),
    metric(
      "Runtime",
      `${compactNumber.format(tick.busFrameCount)} bus frames`,
      `${compactNumber.format(tick.degradedServices)} degraded · ${compactNumber.format(tick.failedServices)} failed`,
    ),
    metric(
      "Sensors",
      `${tick.canState} / ${tick.cameraState} / ${tick.gpsState}`,
      `${tick.guardrail ? "guardrail active" : "guardrail idle"} · ${tick.override ? "override active" : "override idle"}`,
    ),
    metric(
      "Steering",
      `${compactNumber.format(tick.steeringTorque)} torque`,
      `${compactNumber.format(tick.requestedSpeedMps - tick.effectiveSpeedMps)} m/s delta`,
    ),
    metric(
      "State",
      tick.risk,
      `${tick.override ? "driver override active" : "driver override inactive"} · ${tick.guardrail ? "guardrail active" : "guardrail idle"}`,
    ),
  ].join("");

  serviceGrid.innerHTML = tick.serviceFrames
    .map((frame) => {
      return `
        <article class="service-card">
          <div class="service-topline">
            <p class="service-name">${frame.serviceId}</p>
            <span class="chip ${chipClass(frame.state)}">${frame.state}</span>
          </div>
          <p class="service-topic">${frame.topic} · seq ${frame.sequence} · ${frame.payloadKind}</p>
          <div class="payload-block">${frame.payloadSummary}</div>
        </article>
      `;
    })
    .join("");
}

function render() {
  renderSummary();
  renderTimeline();
  renderDetail();
  syncPlayback();
}

function liveLabel(mode) {
  return mode === "runtime" ? "Runtime Live" : "Simulator Live";
}

async function boot() {
  const response = await fetch("/api/dashboard");
  state.data = await response.json();
  setLiveStatus("Snapshot ready", "idle");
  render();
}

boot();
