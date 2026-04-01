# Ledger

Generated on: 2026-04-01

## Table Of Contents

1. [Repository State](#repository-state)
2. [Runtime Overview](#runtime-overview)
3. [Launch Plan](#launch-plan)
4. [Validation Summaries](#validation-summaries)
5. [Production Verification](#production-verification)
6. [Documentation Headings](#documentation-headings)
7. [Tags](#tags)

## Repository State

- branch: `main`
- generated docs: `docs/ledger.md`, `docs/hyperdata.json`

## Runtime Overview

```text
openpilot-zig
Source fork: https://github.com/stussysenik/openpilot
Profile: desktop
Safety mode: observer
Subsystems: 9 total, 1 scaffolded, 5 active
Services: 8 defined, 4 critical, 7 ready, 1 degraded, 9 events

Subsystem inventory
- common: common -> src/openpilot/common [scaffolded] (foundation)
- cereal: cereal -> src/openpilot/cereal [in-progress] (foundation)
- system/manager: system/manager -> src/openpilot/system/manager.zig [in-progress] (runtime)
- system/hardware: system/hardware -> src/openpilot/system/hardware/virtual.zig [in-progress] (runtime)
- selfdrive/control: selfdrive/controls -> src/openpilot/selfdrive/controller.zig [in-progress] (vehicle)
- selfdrive/location: selfdrive/locationd -> src/openpilot/selfdrive [planned] (vehicle)
- selfdrive/model: selfdrive/modeld -> src/openpilot/selfdrive [planned] (vehicle)
- selfdrive/monitoring: selfdrive/monitoring -> src/openpilot/selfdrive [planned] (safety)
- tools/cli: tools -> src/openpilot/app.zig [in-progress] (tooling)
```

## Launch Plan

```text
Runtime launch plan
1. manager [bootstrap] restart always, 1 Hz
   argv: elixir tools/elixir/service_stub.exs manager ok bootstrap
2. logmessaged [observability] restart always, 10 Hz
   argv: elixir tools/elixir/service_stub.exs logmessaged ok observability
3. pandad [devices] restart on-failure, 100 Hz
   argv: elixir tools/elixir/service_stub.exs pandad ok devices
4. camerad [devices] restart on-failure, 20 Hz
   argv: elixir tools/elixir/service_stub.exs camerad ok devices
5. locationd [localization] restart on-failure, 20 Hz
   argv: elixir tools/elixir/service_stub.exs locationd ok localization
6. modeld [perception] restart on-failure, 20 Hz
   argv: elixir tools/elixir/service_stub.exs modeld ok perception
7. monitoringd [perception] restart on-failure, 10 Hz
   argv: elixir tools/elixir/service_stub.exs monitoringd ok perception
8. selfdrived [control] restart on-failure, 100 Hz
   argv: elixir tools/elixir/service_stub.exs selfdrived ok control
```

## Validation Summaries

### Simulator Telemetry

```text
anomaly_notes=camera-drop,can-fault,gps-jitter
avg_speed_mps=6.0
degraded_stream_ticks=2
failed_stream_ticks=1
max_brake_percent=100.0
max_camera_latency_ms=180
max_gps_horizontal_error_m=6.5
min_camera_frames=2
min_can_rx_frames=0
min_gps_satellites=4
override_ticks=1
peak_degraded_services=4
peak_failed_services=3
ticks=8
```

### Payload Playback

```text
degraded_camera_ticks=1
failed_can_ticks=1
max_exposure_ratio=1.82
min_lane_confidence=0.48
min_lead_distance_m=18.0
notable_scenes=camera-drop:camera-drop,can-fault:can-fault,gps-jitter:gps-jitter
reduced_frame_ticks=0
ticks=8
total_can_frames=28
zero_frame_ticks=1
```

### Runtime Message Bus

```text
car_state_frames=11
controls_state_frames=12
degraded_frames=10
device_state_frames=13
failed_frames=6
last_sequence=70
lifecycle_frames=22
live_pose_frames=12
model_v2_frames=11
retained_frames=70
road_camera_state_frames=8
schema_frames=48
services=camerad,locationd,logmessaged,manager,modeld,monitoringd,pandad,selfdrived
```

### Playback Schema

```text
degraded_can_ticks=0
failed_device_ticks=1
guardrail_ticks=3
max_curvature_guardrail_delta=0.014
max_gps_error_m=6.5
max_speed_guardrail_delta_mps=9.0
min_camera_width=1280
min_lane_confidence=0.48
notable_notes=camera-drop,can-fault,gps-jitter
override_ticks=1
ticks=8
```

### Dashboard Snapshot

```text
guardrail_ticks=3
intervention_ticks=2
live_modes=simulator,runtime
live_speed_default=4
notable_notes=camera-drop,can-fault,driver-override,gps-jitter
override_ticks=1
peak_degraded_services=4
peak_failed_services=3
peak_tick_bus_frames=14
published_frames=70
risk_states=caution,intervention,nominal
runtime_fail_service_default=pandad
runtime_live_payload_surface=true
runtime_live_source=runtimeDaemonSupervisor
runtime_live_topics=carState,controlsState,deviceState,livePose,modelV2,roadCameraState
runtime_supervision_surface=true
scenario_name=virtual_commute.csv
schema_frames=48
simulator_live_source=zigRuntimeStream
streaming_operator_surface=true
ticks=8
```

### Replay Summary

```text
caution_ticks=2
guardrail_ticks=3
intervention_ticks=2
max_abs_jerk_mps3=7.55
max_brake_percent=100.0
nominal_ticks=4
notable_notes=camera-drop,can-fault,driver-override,gps-jitter
override_ticks=1
peak_failed_services=3
ticks=8
```

## Production Verification

```text
dashboard_summary=true
fail_service=pandad
live_modes=simulator,runtime
replay_summary=true
runtime_complete_event=true
runtime_guardrail_ticks=3
runtime_intervention_ticks=2
runtime_live_payload_surface=true
runtime_live_sse=true
runtime_live_topics=carState,controlsState,deviceState,livePose,modelV2,monitoringState,roadCameraState
runtime_published_frames=74
runtime_replay_ticks=8
runtime_reset_event=true
runtime_restart_detected=true
runtime_risk_states=caution,intervention,nominal
runtime_tick_events=11
scenario_name=virtual_commute.csv
sim_export=true
status=pass
zig_tests=true
```

## Documentation Headings

### `docs/architecture.md`

- `# Architecture`
- `## Goal`
- `## Current Direction`
- `### 1. Shared Core First`
- `### 2. Deterministic Runtime Supervision`
- `### 3. Typed Event Publication`
- `### 4. Virtual Hardware Before Real Hardware`
- `### 5. Simulator-First Control`
- `### 6. Documentation As Part Of The Runtime`

### `docs/roadmap.md`

- `# Roadmap`
- `## Phase 1: Foundation`
- `## Phase 2: Runtime`
- `## Phase 3: Control Path`
- `## Phase 4: Hardware`
- `## Phase 5: Validation`

### `docs/source-map.md`

- `# Source Map`
- `## Source Fork`
- `## Initial Mapping`
- `## Porting Rule`

### `progress.md`

- `# openpilot-zig Progress`
- `## Legend`
- `## Snapshot`
- `## Phase Tracker`
- `## Immediate Next Steps`
- `## Decisions`

### `readme.md`

- `# openpilot-zig`
- `## Table Of Contents`
- `## Why This Exists`
- `## Current Status`
- `## Repository Layout`
- `## Getting Started`
- `## Commit And Release Flow`
- `## OpenSpec Loop`
- `## Auto-Documentation`
- `## Documentation`
- `## Source Reference`

## Tags

### Milestones

- `milestone/runtime-foundation`
- `milestone/release-automation`
- `milestone/tracking-roadmap`
- `milestone/runtime-supervisor`
- `milestone/virtual-hardware`
- `milestone/control-replay`
- `milestone/runtime-process-hooks`
- `milestone/virtual-sensor-streams`
- `milestone/virtual-payload-playback`
- `milestone/cereal-playback-schemas`
- `milestone/runtime-message-bus`
- `milestone/simulator-dashboard`
- `milestone/simulator-dashboard-streaming`
- `milestone/simulator-dashboard-runtime-stream`
- `milestone/runtime-daemon-live-stream`
- `milestone/runtime-daemon-payloads`
- `milestone/runtime-worker-telemetry`
- `milestone/openspec-production-loop`

### All Tags

- `milestone/runtime-foundation`
- `milestone/release-automation`
- `milestone/tracking-roadmap`
- `milestone/runtime-supervisor`
- `milestone/virtual-hardware`
- `milestone/control-replay`
- `milestone/runtime-process-hooks`
- `milestone/virtual-sensor-streams`
- `milestone/virtual-payload-playback`
- `milestone/cereal-playback-schemas`
- `milestone/runtime-message-bus`
- `milestone/simulator-dashboard`
- `milestone/simulator-dashboard-streaming`
- `milestone/simulator-dashboard-runtime-stream`
- `milestone/runtime-daemon-live-stream`
- `milestone/runtime-daemon-payloads`
- `milestone/runtime-worker-telemetry`
- `milestone/openspec-production-loop`
