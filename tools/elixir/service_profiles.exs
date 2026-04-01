defmodule OpenpilotZig.ServiceProfiles do
  @moduledoc false

  @profiles %{
    "manager" => %{
      phase: "bootstrap",
      cadence_hz: 1,
      fail_tick: 18,
      speed_mps: %{min: 0.0, max: 0.5},
      curvature: %{min: -0.01, max: 0.01},
      can_frames: %{min: 0, max: 2},
      camera: %{fps: 0, exposure_us: 0, gain_db: 0.0, resolution: "n/a"},
      gps: %{fix: :cold_start, hdop: %{min: 3.5, max: 6.0}, satellites: %{min: 0, max: 4}},
      brake: %{percent: %{min: 0.0, max: 0.0}, jerk_mps3: %{min: -0.2, max: 0.2}},
      steer: %{torque: %{min: -0.05, max: 0.05}, rate_deg_s: %{min: 0.0, max: 1.0}},
      scene_label: "supervision-bootstrap",
      notes: "Owns startup ordering, service health, and recovery policy."
    },
    "logmessaged" => %{
      phase: "observability",
      cadence_hz: 10,
      fail_tick: 20,
      speed_mps: %{min: 0.0, max: 3.0},
      curvature: %{min: -0.02, max: 0.02},
      can_frames: %{min: 8, max: 24},
      camera: %{fps: 0, exposure_us: 0, gain_db: 0.0, resolution: "n/a"},
      gps: %{fix: :passive, hdop: %{min: 1.0, max: 2.5}, satellites: %{min: 6, max: 12}},
      brake: %{percent: %{min: 0.0, max: 1.0}, jerk_mps3: %{min: -0.5, max: 0.5}},
      steer: %{torque: %{min: -0.1, max: 0.1}, rate_deg_s: %{min: 0.0, max: 2.0}},
      scene_label: "logging-fanout",
      notes: "Low-rate telemetry aggregation and structured event emission."
    },
    "pandad" => %{
      phase: "devices",
      cadence_hz: 100,
      fail_tick: 8,
      speed_mps: %{min: 0.0, max: 32.0},
      curvature: %{min: -0.18, max: 0.18},
      can_frames: %{min: 64, max: 256},
      camera: %{fps: 0, exposure_us: 0, gain_db: 0.0, resolution: "n/a"},
      gps: %{fix: :relay, hdop: %{min: 0.8, max: 1.8}, satellites: %{min: 8, max: 14}},
      brake: %{percent: %{min: 0.0, max: 100.0}, jerk_mps3: %{min: -6.0, max: 6.0}},
      steer: %{torque: %{min: -1.5, max: 1.5}, rate_deg_s: %{min: 0.0, max: 45.0}},
      scene_label: "can-safety-boundary",
      notes: "CAN transport and safety gate with actuator-critical timing."
    },
    "camerad" => %{
      phase: "devices",
      cadence_hz: 20,
      fail_tick: 10,
      speed_mps: %{min: 0.0, max: 18.0},
      curvature: %{min: -0.08, max: 0.08},
      can_frames: %{min: 0, max: 24},
      camera: %{fps: 20, exposure_us: %{min: 6_000, max: 14_000}, gain_db: %{min: 2.0, max: 18.0}, resolution: "1920x1080"},
      gps: %{fix: :background, hdop: %{min: 1.2, max: 3.0}, satellites: %{min: 4, max: 10}},
      brake: %{percent: %{min: 0.0, max: 8.0}, jerk_mps3: %{min: -1.0, max: 1.0}},
      steer: %{torque: %{min: -0.2, max: 0.2}, rate_deg_s: %{min: 0.0, max: 4.0}},
      scene_label: "frame-ingest",
      notes: "Camera ingress, frame pacing, and exposure stability."
    },
    "locationd" => %{
      phase: "localization",
      cadence_hz: 20,
      fail_tick: 12,
      speed_mps: %{min: 0.0, max: 28.0},
      curvature: %{min: -0.12, max: 0.12},
      can_frames: %{min: 12, max: 64},
      camera: %{fps: 0, exposure_us: 0, gain_db: 0.0, resolution: "n/a"},
      gps: %{fix: :fusion, hdop: %{min: 0.7, max: 1.6}, satellites: %{min: 9, max: 16}},
      brake: %{percent: %{min: 0.0, max: 12.0}, jerk_mps3: %{min: -1.5, max: 1.5}},
      steer: %{torque: %{min: -0.35, max: 0.35}, rate_deg_s: %{min: 0.0, max: 10.0}},
      scene_label: "pose-fusion",
      notes: "Pose estimation, calibration, and GPS/CAN fusion."
    },
    "modeld" => %{
      phase: "perception",
      cadence_hz: 20,
      fail_tick: 14,
      speed_mps: %{min: 0.0, max: 34.0},
      curvature: %{min: -0.22, max: 0.22},
      can_frames: %{min: 16, max: 72},
      camera: %{fps: 20, exposure_us: %{min: 5_000, max: 12_000}, gain_db: %{min: 1.0, max: 14.0}, resolution: "1920x1080"},
      gps: %{fix: :supporting, hdop: %{min: 0.9, max: 2.2}, satellites: %{min: 6, max: 14}},
      brake: %{percent: %{min: 0.0, max: 18.0}, jerk_mps3: %{min: -2.5, max: 2.5}},
      steer: %{torque: %{min: -0.5, max: 0.5}, rate_deg_s: %{min: 0.0, max: 12.0}},
      scene_label: "scene-understanding",
      notes: "Model inference and path-geometry extraction from camera input."
    },
    "monitoringd" => %{
      phase: "perception",
      cadence_hz: 10,
      fail_tick: 11,
      speed_mps: %{min: 0.0, max: 26.0},
      curvature: %{min: -0.10, max: 0.10},
      can_frames: %{min: 6, max: 30},
      camera: %{fps: 10, exposure_us: %{min: 4_000, max: 9_000}, gain_db: %{min: 1.0, max: 10.0}, resolution: "1280x720"},
      gps: %{fix: :passive, hdop: %{min: 1.0, max: 2.8}, satellites: %{min: 5, max: 11}},
      brake: %{percent: %{min: 0.0, max: 25.0}, jerk_mps3: %{min: -2.0, max: 2.0}},
      steer: %{torque: %{min: -0.15, max: 0.15}, rate_deg_s: %{min: 0.0, max: 3.0}},
      scene_label: "driver-watchdog",
      notes: "Driver monitoring, watchdog behavior, and safety escalation."
    },
    "selfdrived" => %{
      phase: "control",
      cadence_hz: 100,
      fail_tick: 9,
      speed_mps: %{min: 0.0, max: 36.0},
      curvature: %{min: -0.25, max: 0.25},
      can_frames: %{min: 32, max: 128},
      camera: %{fps: 20, exposure_us: %{min: 5_500, max: 11_500}, gain_db: %{min: 2.0, max: 16.0}, resolution: "1920x1080"},
      gps: %{fix: :control_fusion, hdop: %{min: 0.8, max: 1.8}, satellites: %{min: 8, max: 15}},
      brake: %{percent: %{min: 0.0, max: 100.0}, jerk_mps3: %{min: -7.0, max: 7.0}},
      steer: %{torque: %{min: -1.0, max: 1.0}, rate_deg_s: %{min: 0.0, max: 30.0}},
      scene_label: "actuation-orchestration",
      notes: "High-level control arbitration, output gating, and override handling."
    }
  }

  def all, do: @profiles

  def service_ids do
    Map.keys(@profiles)
  end

  def fetch!(service_id), do: Map.fetch!(@profiles, service_id)

  def fetch(service_id), do: Map.fetch(@profiles, service_id)

  def scene_label(service_id) do
    @profiles
    |> Map.fetch!(service_id)
    |> Map.fetch!(:scene_label)
  end

  def phase(service_id) do
    @profiles
    |> Map.fetch!(service_id)
    |> Map.fetch!(:phase)
  end

  def render do
    Enum.map_join(service_ids(), "\n", fn service_id ->
      profile = fetch!(service_id)

      [
        service_id,
        profile.phase,
        Integer.to_string(profile.cadence_hz),
        Integer.to_string(profile.fail_tick)
      ]
      |> Enum.join("|")
    end)
  end
end
