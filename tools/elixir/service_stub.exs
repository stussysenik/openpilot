defmodule OpenpilotZig.ServiceStub do
  @interval_ms 150
  @daemon_fail_after_ticks 8

  def main(args) do
    case args do
      [service_id, mode, phase] ->
        emit(service_id, mode, phase)

      _ ->
        IO.puts(
          :stderr,
          "usage: elixir tools/elixir/service_stub.exs <service_id> <ok|fail|daemon|daemon-fail> <phase>"
        )

        System.halt(64)
    end
  end

  defp emit(service_id, "ok", phase) do
    emit_line(json_line(frame_fields(service_id, "ok", phase, 0, "ready", "nominal")))
  end

  defp emit(service_id, "fail", phase) do
    emit_line(json_line(frame_fields(service_id, "fail", phase, 0, "failed", "critical") ++ terminal_fields("simulated-failure", 17)))
    IO.puts(:stderr, "simulated failure for #{service_id} in #{phase}")
    System.halt(17)
  end

  defp emit(service_id, "daemon", phase) do
    daemon_loop(service_id, phase, 0)
  end

  defp emit(service_id, "daemon-fail", phase) do
    daemon_fail_loop(service_id, phase, 0)
  end

  defp emit(_service_id, mode, _phase) do
    IO.puts(:stderr, "unexpected mode #{mode}")
    System.halt(65)
  end

  defp daemon_loop(service_id, phase, tick) do
    emit_line(json_line(frame_fields(service_id, "daemon", phase, tick, "ready", health_for(service_id, phase, tick))))
    Process.sleep(interval_ms(service_id, phase, tick))
    daemon_loop(service_id, phase, tick + 1)
  end

  defp daemon_fail_loop(service_id, phase, tick) when tick < @daemon_fail_after_ticks do
    emit_line(json_line(frame_fields(service_id, "daemon-fail", phase, tick, "ready", health_for(service_id, phase, tick))))
    Process.sleep(interval_ms(service_id, phase, tick))
    daemon_fail_loop(service_id, phase, tick + 1)
  end

  defp daemon_fail_loop(service_id, phase, tick) do
    fields =
      frame_fields(service_id, "daemon-fail", phase, tick, "failed", "critical") ++
        terminal_fields("simulated-daemon-failure", 17)

    emit_line(json_line(fields))
    IO.puts(:stderr, "simulated daemon failure for #{service_id} in #{phase} at tick #{tick}")
    System.halt(17)
  end

  defp frame_fields(service_id, mode, phase, tick, state, health) do
    [
      {"kind", "telemetry"},
      {"service", service_id},
      {"phase", phase},
      {"tick", tick},
      {"scene_tag", scene_tag(service_id, phase, tick)},
      {"mode", mode},
      {"state", state},
      {"health", health}
    ] ++ service_fields(service_id, phase, tick)
  end

  defp service_fields("pandad", phase, tick) do
    base = seed("pandad", phase, tick)

    [
      {"speed_mps", float_value(4.0 + rem(base, 18) / 3.0)},
      {"requested_speed_mps", float_value(6.0 + rem(base, 24) / 4.0)},
      {"can_rx_frames", 120 + tick * 18 + rem(base, 7)},
      {"can_tx_frames", 90 + tick * 12 + rem(base, 5)},
      {"driver_override", bool_value(rem(base, 11) == 0)}
    ]
  end

  defp service_fields("camerad", phase, tick) do
    base = seed("camerad", phase, tick)
    width_height = camera_resolution(phase)

    [
      {"camera_frames", 30 * (tick + 1) + rem(base, 9)},
      {"camera_latency_ms", 14 + rem(base, 10)},
      {"camera_width", elem(width_height, 0)},
      {"camera_height", elem(width_height, 1)},
      {"lane_confidence", float_value(0.58 + rem(base, 35) / 100.0)},
      {"lead_distance_m", float_value(18.0 + rem(base, 80) / 5.0)},
      {"exposure_ratio", float_value(0.72 + rem(base, 20) / 100.0)}
    ]
  end

  defp service_fields("locationd", phase, tick) do
    base = seed("locationd", phase, tick)

    [
      {"gps_satellites", 8 + rem(base, 6)},
      {"gps_horizontal_error_m", float_value(0.9 + rem(base, 25) / 20.0)}
    ]
  end

  defp service_fields("modeld", phase, tick) do
    base = seed("modeld", phase, tick)

    [
      {"requested_curvature", float_value((rem(base, 40) - 20) / 1000.0)},
      {"effective_curvature", float_value((rem(base + 3, 36) - 18) / 1100.0)},
      {"lane_confidence", float_value(0.63 + rem(base, 30) / 100.0)},
      {"lead_distance_m", float_value(22.0 + rem(base, 90) / 6.0)}
    ]
  end

  defp service_fields("selfdrived", phase, tick) do
    base = seed("selfdrived", phase, tick)

    [
      {"effective_speed_mps", float_value(5.0 + rem(base, 34) / 4.0)},
      {"accel_mps2", float_value((rem(base, 15) - 7) / 10.0)},
      {"brake_percent", float_value(rem(base, 10) * 7.5)},
      {"steering_torque", float_value((rem(base, 13) - 6) / 10.0)},
      {"driver_override", bool_value(rem(base, 9) == 0)},
      {"guardrail", guardrail_for(phase, tick)}
    ]
  end

  defp service_fields("monitoringd", phase, tick) do
    base = seed("monitoringd", phase, tick)

    [
      {"monitoring_note", monitoring_note(phase, tick, base)}
    ]
  end

  defp service_fields("logmessaged", phase, tick) do
    base = seed("logmessaged", phase, tick)

    [
      {"log_note", log_note("logmessaged", phase, tick, base)}
    ]
  end

  defp service_fields("manager", phase, tick) do
    base = seed("manager", phase, tick)

    [
      {"log_note", log_note("manager", phase, tick, base)}
    ]
  end

  defp service_fields(service_id, phase, tick) do
    base = seed(service_id, phase, tick)

    [
      {"log_note", log_note(service_id, phase, tick, base)}
    ]
  end

  defp terminal_fields(reason, exit_code) do
    [
      {"failure_reason", reason},
      {"exit_code", exit_code}
    ]
  end

  defp scene_tag(service_id, phase, tick) do
    signal = signal_name(service_id, phase, tick)
    "#{service_id}:#{phase}:#{signal}"
  end

  defp monitoring_note(phase, tick, base) do
    "phase=#{phase} tick=#{tick} attentive=#{bool_value(rem(base, 2) == 0)} alert=#{alert_level(base)}"
  end

  defp log_note(service_id, phase, tick, base) do
    "service=#{service_id} phase=#{phase} tick=#{tick} signal=#{signal_name(service_id, phase, tick)} bias=#{rem(base, 17)}"
  end

  defp guardrail_for(phase, tick) do
    rem(seed("guardrail", phase, tick), 4) != 0
  end

  defp camera_resolution(phase) do
    case phase do
      "bootstrap" -> {1280, 720}
      "devices" -> {1280, 720}
      "localization" -> {1440, 810}
      "perception" -> {1920, 1080}
      "control" -> {1920, 1080}
      "observability" -> {1024, 576}
      _ -> {1280, 720}
    end
  end

  defp health_for(service_id, phase, tick) do
    base = seed(service_id, phase, tick)

    cond do
      rem(base, 29) == 0 -> "critical"
      rem(base, 11) == 0 -> "warning"
      true -> "nominal"
    end
  end

  defp interval_ms(service_id, phase, tick) do
    @interval_ms + rem(seed(service_id, phase, tick), 5) * 20
  end

  defp signal_name(service_id, phase, tick) do
    case rem(seed(service_id, phase, tick), 6) do
      0 -> "steady"
      1 -> "ramp"
      2 -> "drift"
      3 -> "recover"
      4 -> "hold"
      _ -> "settle"
    end
  end

  defp alert_level(seed) do
    case rem(seed, 4) do
      0 -> "low"
      1 -> "medium"
      2 -> "elevated"
      _ -> "critical"
    end
  end

  defp seed(service_id, phase, tick) when is_binary(service_id) and is_binary(phase) and is_integer(tick) do
    byte_sum(service_id) + byte_sum(phase) + tick * 13
  end

  defp byte_sum(value) do
    value
    |> String.to_charlist()
    |> Enum.reduce(0, fn codepoint, acc -> acc + codepoint end)
  end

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
