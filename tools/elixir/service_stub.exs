defmodule OpenpilotZig.ServiceStub do
  @default_profile_path Path.expand("service_profiles.exs", __DIR__)

  def main(args) do
    case args do
      [service_id, mode, phase] ->
        emit(service_id, mode, phase, @default_profile_path)

      [service_id, mode, phase, profile_path] ->
        emit(service_id, mode, phase, profile_path)

      _ ->
        IO.puts(
          :stderr,
          "usage: elixir tools/elixir/service_stub.exs <service_id> <ok|fail|daemon|daemon-fail> <phase> [profile_path]"
        )

        System.halt(64)
    end
  end

  defp emit(service_id, mode, phase, profile_path) when is_binary(profile_path) do
    profile = load_profile!(profile_path, service_id)

    case mode do
      "ok" ->
        emit_line(json_line(frame_fields(service_id, "ok", phase, 0, "ready", "nominal", profile)))

      "fail" ->
        emit_line(
          json_line(
            frame_fields(service_id, "fail", phase, 0, "failed", "critical", profile) ++
              terminal_fields("simulated-failure", 17)
          )
        )

        IO.puts(:stderr, "simulated failure for #{service_id} in #{phase}")
        System.halt(17)

      "daemon" ->
        daemon_loop(service_id, phase, profile, 0)

      "daemon-fail" ->
        daemon_fail_loop(service_id, phase, profile, 0)

      _ ->
        emit_invalid_mode(mode)
    end
  end

  defp emit_invalid_mode(mode) do
    IO.puts(:stderr, "unexpected mode #{mode}")
    System.halt(65)
  end

  defp daemon_loop(service_id, phase, profile, tick) do
    emit_line(
      json_line(
        frame_fields(service_id, "daemon", phase, tick, "ready", health_for(profile, tick), profile)
      )
    )

    Process.sleep(interval_ms(profile, tick))
    daemon_loop(service_id, phase, profile, tick + 1)
  end

  defp daemon_fail_loop(service_id, phase, profile, tick) do
    if tick < fail_tick(profile) do
      emit_line(
        json_line(
          frame_fields(service_id, "daemon-fail", phase, tick, "ready", health_for(profile, tick), profile)
        )
      )

      Process.sleep(interval_ms(profile, tick))
      daemon_fail_loop(service_id, phase, profile, tick + 1)
    else
      fields =
        frame_fields(service_id, "daemon-fail", phase, tick, "failed", "critical", profile) ++
          terminal_fields("simulated-daemon-failure", 17)

      emit_line(json_line(fields))
      IO.puts(:stderr, "simulated daemon failure for #{service_id} in #{phase} at tick #{tick}")
      System.halt(17)
    end
  end

  defp frame_fields(service_id, mode, phase, tick, state, health, profile) do
    [
      {"kind", "telemetry"},
      {"service", service_id},
      {"phase", phase},
      {"tick", tick},
      {"scene_tag", scene_tag(service_id, phase, tick, profile)},
      {"mode", mode},
      {"state", state},
      {"health", health}
    ] ++ service_fields(service_id, phase, profile, tick)
  end

  defp service_fields("pandad", phase, profile, tick) do
    cycle = profile_cycle(profile)
    speed = sample_range(Map.fetch!(profile, :speed_mps), tick, cycle)
    can_rx = sample_integer_range(Map.fetch!(profile, :can_frames), tick, cycle + 2)
    can_tx = Kernel.max(0, can_rx - 24 - rem(tick * 7 + cycle, 19))

    [
      {"speed_mps", float_value(speed)},
      {"requested_speed_mps", float_value(Kernel.min(sample_max(Map.fetch!(profile, :speed_mps)), speed + 2.5 + bounce_fraction(tick + 1, cycle) * 1.8))},
      {"can_rx_frames", can_rx},
      {"can_tx_frames", can_tx},
      {"driver_override", bool_value(driver_override?(profile, tick, phase))}
    ]
  end

  defp service_fields("camerad", _phase, profile, tick) do
    cycle = profile_cycle(profile)
    {width, height} = camera_resolution(profile)
    fps = get_in(profile, [:camera, :fps]) || 0
    exposure_us = sample_range(get_in(profile, [:camera, :exposure_us]), tick, cycle)
    gain_db = sample_range(get_in(profile, [:camera, :gain_db]), tick + 1, cycle)

    [
      {"camera_frames", fps * (tick + 1) + rem(tick + cycle, 7)},
      {"camera_latency_ms", Kernel.max(14, div(1000, Kernel.max(fps, 1)) + rem(tick + cycle, 8))},
      {"camera_width", width},
      {"camera_height", height},
      {"lane_confidence", float_value(0.58 + bounce_fraction(tick + 1, cycle + 1) * 0.34)},
      {"lead_distance_m", float_value(18.0 + bounce_fraction(tick + 2, cycle + 2) * 24.0)},
      {"exposure_ratio", float_value(Kernel.max(0.45, Kernel.min(2.25, exposure_us / 10_000.0 + gain_db / 40.0)))}
    ]
  end

  defp service_fields("locationd", _phase, profile, tick) do
    cycle = profile_cycle(profile)
    hdop = sample_range(get_in(profile, [:gps, :hdop]), tick, cycle + 2)

    [
      {"gps_satellites", sample_integer_range(get_in(profile, [:gps, :satellites]), tick, cycle)},
      {"gps_horizontal_error_m", float_value(hdop * 0.95)}
    ]
  end

  defp service_fields("modeld", _phase, profile, tick) do
    cycle = profile_cycle(profile)
    requested_curvature = sample_signed_range(Map.fetch!(profile, :curvature), tick, cycle)

    [
      {"requested_curvature", float_value(requested_curvature)},
      {"effective_curvature", float_value(requested_curvature * 0.78)},
      {"lane_confidence", float_value(0.61 + bounce_fraction(tick + 2, cycle + 1) * 0.31)},
      {"lead_distance_m", float_value(22.0 + bounce_fraction(tick + 3, cycle + 2) * 20.0)}
    ]
  end

  defp service_fields("selfdrived", phase, profile, tick) do
    cycle = profile_cycle(profile)
    effective_speed = sample_range(Map.fetch!(profile, :speed_mps), tick, cycle)
    brake_percent = sample_range(get_in(profile, [:brake, :percent]), tick + 1, cycle)
    steering_torque = sample_signed_range(get_in(profile, [:steer, :torque]), tick, cycle)
    driver_override = driver_override?(profile, tick, phase)

    [
      {"effective_speed_mps", float_value(effective_speed)},
      {"accel_mps2", float_value(sample_signed_range(get_in(profile, [:brake, :jerk_mps3]), tick, cycle) / 3.0)},
      {"brake_percent", float_value(brake_percent)},
      {"steering_torque", float_value(steering_torque)},
      {"driver_override", bool_value(driver_override)},
      {"guardrail", guardrail_for(profile, phase, tick, brake_percent, driver_override)}
    ]
  end

  defp service_fields("monitoringd", phase, profile, tick) do
    cycle = profile_cycle(profile)

    [
      {"monitoring_note", monitoring_note(profile, phase, tick, cycle)}
    ]
  end

  defp service_fields("logmessaged", phase, profile, tick) do
    cycle = profile_cycle(profile)

    [
      {"log_note", log_note("logmessaged", profile, phase, tick, cycle)}
    ]
  end

  defp service_fields("manager", phase, profile, tick) do
    cycle = profile_cycle(profile)

    [
      {"log_note", log_note("manager", profile, phase, tick, cycle)}
    ]
  end

  defp service_fields(service_id, phase, profile, tick) do
    cycle = profile_cycle(profile)

    [
      {"log_note", log_note(service_id, profile, phase, tick, cycle)}
    ]
  end

  defp terminal_fields(reason, exit_code) do
    [
      {"failure_reason", reason},
      {"exit_code", exit_code}
    ]
  end

  defp scene_tag(service_id, phase, tick, profile) do
    "#{service_id}:#{phase}:#{Map.fetch!(profile, :scene_label)}:#{tick}"
  end

  defp monitoring_note(profile, phase, tick, cycle) do
    attentive = if(rem(tick + cycle, 2) == 0, do: "true", else: "false")
    "phase=#{phase} tick=#{tick} attentive=#{attentive} alert=#{alert_level(tick, cycle)} note=#{Map.fetch!(profile, :notes)}"
  end

  defp log_note(service_id, profile, phase, tick, cycle) do
    "service=#{service_id} phase=#{phase} tick=#{tick} cadence=#{Map.fetch!(profile, :cadence_hz)}Hz scene=#{Map.fetch!(profile, :scene_label)} signal=#{signal_name(tick, cycle)}"
  end

  defp guardrail_for(profile, _phase, tick, brake_percent, driver_override) do
    brake_threshold = sample_max(get_in(profile, [:brake, :percent])) * 0.35
    driver_override or brake_percent >= brake_threshold or rem(tick + profile_cycle(profile), 3) == 1
  end

  defp camera_resolution(profile) do
    case get_in(profile, [:camera, :resolution]) do
      "n/a" -> {0, 0}
      value when is_binary(value) ->
        case String.split(value, "x", parts: 2) do
          [width, height] -> {String.to_integer(width), String.to_integer(height)}
          _ -> {1280, 720}
        end

      _ -> {1280, 720}
    end
  end

  defp health_for(profile, tick) do
    cadence = Map.fetch!(profile, :cadence_hz)
    fail_tick = fail_tick(profile)
    warning_mod = Kernel.max(4, div(fail_tick + cadence, 3))
    critical_mod = Kernel.max(6, div(fail_tick + cadence, 2))

    cond do
      tick > 0 and rem(tick + cadence, critical_mod) == 0 -> "critical"
      tick > 0 and rem(tick + cadence, warning_mod) == 0 -> "warning"
      true -> "nominal"
    end
  end

  defp interval_ms(profile, tick) do
    cadence = Kernel.max(Map.fetch!(profile, :cadence_hz), 1)
    base_ms = Kernel.max(30, Integer.floor_div(1_000, cadence))
    base_ms + rem(tick + cadence, 4) * 8
  end

  defp signal_name(tick, cycle) do
    case rem(tick + cycle, 6) do
      0 -> "steady"
      1 -> "ramp"
      2 -> "drift"
      3 -> "recover"
      4 -> "hold"
      _ -> "settle"
    end
  end

  defp alert_level(tick, cycle) do
    case rem(tick + cycle, 4) do
      0 -> "low"
      1 -> "medium"
      2 -> "elevated"
      _ -> "critical"
    end
  end

  defp load_profile!(profile_path, service_id) do
    Code.require_file(profile_path)
    OpenpilotZig.ServiceProfiles.fetch!(service_id)
  end

  defp fail_tick(profile) do
    Map.fetch!(profile, :fail_tick)
  end

  defp profile_cycle(profile) do
    profile
    |> Map.fetch!(:cadence_hz)
    |> div(10)
    |> Kernel.max(3)
    |> Kernel.min(12)
  end

  defp driver_override?(profile, tick, phase) do
    cadence = Map.fetch!(profile, :cadence_hz)
    rem(tick + cadence + String.length(phase), Kernel.max(4, profile_cycle(profile) + 1)) == 0
  end

  defp bounce_fraction(tick, cycle) do
    span = Kernel.max(cycle - 1, 1)
    phase = rem(tick, span * 2)
    step = if phase <= span, do: phase, else: span * 2 - phase
    step / span
  end

  defp sample_range(value, _tick, _cycle) when is_integer(value) or is_float(value), do: value

  defp sample_range(%{min: min, max: max}, tick, cycle) do
    min + (max - min) * bounce_fraction(tick, cycle)
  end

  defp sample_signed_range(%{min: min, max: max}, tick, cycle) do
    midpoint = (min + max) / 2.0
    amplitude = (max - min) / 2.0
    midpoint + amplitude * (bounce_fraction(tick, cycle) * 2.0 - 1.0)
  end

  defp sample_integer_range(range, tick, cycle) do
    range
    |> sample_range(tick, cycle)
    |> round()
  end

  defp sample_max(%{max: max}), do: max
  defp sample_max(value) when is_integer(value) or is_float(value), do: value

  defp bool_value(true), do: true
  defp bool_value(false), do: false

  defp float_value(value), do: :erlang.float_to_binary(value, decimals: 3) |> String.to_float()

  defp json_line(fields) do
    fields
    |> Enum.map(fn {key, value} -> "#{json_string(key)}:#{json_value(value)}" end)
    |> Enum.join(",")
    |> then(&"{" <> &1 <> "}")
  end

  defp json_value(value) when is_binary(value), do: json_string(value)
  defp json_value(value) when is_boolean(value), do: if(value, do: "true", else: "false")
  defp json_value(value) when is_integer(value), do: Integer.to_string(value)
  defp json_value(value) when is_float(value), do: :erlang.float_to_binary(value, decimals: 3)
  defp json_value(value), do: json_string(to_string(value))

  defp json_string(value) do
    escaped = escape_json(value)

    "\"" <> escaped <> "\""
  end

  defp emit_line(line) do
    try do
      IO.puts(line)
    rescue
      ErlangError -> System.halt(0)
    end
  end

  defp escape_json(<<>>), do: ""
  defp escape_json(<<"\"", rest::binary>>), do: "\\\"" <> escape_json(rest)
  defp escape_json(<<"\\", rest::binary>>), do: "\\\\" <> escape_json(rest)
  defp escape_json(<<"\b", rest::binary>>), do: "\\b" <> escape_json(rest)
  defp escape_json(<<"\f", rest::binary>>), do: "\\f" <> escape_json(rest)
  defp escape_json(<<"\n", rest::binary>>), do: "\\n" <> escape_json(rest)
  defp escape_json(<<"\r", rest::binary>>), do: "\\r" <> escape_json(rest)
  defp escape_json(<<"\t", rest::binary>>), do: "\\t" <> escape_json(rest)
  defp escape_json(<<char::utf8, rest::binary>>) when char < 0x20 do
    hex = Integer.to_string(char, 16) |> String.upcase() |> String.pad_leading(4, "0")
    "\\u" <> hex <> escape_json(rest)
  end
  defp escape_json(<<char::utf8, rest::binary>>), do: <<char::utf8>> <> escape_json(rest)
end

OpenpilotZig.ServiceStub.main(System.argv())
