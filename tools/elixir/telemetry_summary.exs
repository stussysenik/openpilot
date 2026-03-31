defmodule OpenpilotZig.TelemetrySummary do
  def main do
    lines =
      input_stream()
      |> Stream.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    case lines do
      [] ->
        IO.puts("no trace input")

      [header | rows] ->
        verify_header!(header)
        summary = Enum.reduce(rows, initial_summary(), &accumulate/2)
        render(summary)
    end
  end

  defp verify_header!(
         "tick_ms|speed_mps|target_speed_mps|effective_target_speed_mps|accel_mps2|brake_percent|steering_torque|can_rx_frames|can_tx_frames|camera_frames|camera_latency_ms|gps_satellites|gps_horizontal_error_m|driver_override|can_state|camera_state|gps_state|ready_services|degraded_services|failed_services|note"
       ),
       do: :ok

  defp verify_header!(header), do: raise("unexpected trace header: #{header}")

  defp initial_summary do
    %{
      ticks: 0,
      speed_sum: 0.0,
      max_brake: 0.0,
      override_ticks: 0,
      min_can_rx_frames: nil,
      min_camera_frames: nil,
      max_camera_latency_ms: 0,
      min_gps_satellites: nil,
      max_gps_horizontal_error_m: 0.0,
      degraded_stream_ticks: 0,
      failed_stream_ticks: 0,
      peak_degraded_services: 0,
      peak_failed_services: 0,
      anomaly_notes: MapSet.new()
    }
  end

  defp accumulate(row, summary) do
    [
      _tick_ms,
      speed_mps,
      _target_speed_mps,
      _effective_target_speed_mps,
      _accel_mps2,
      brake_percent,
      _steering_torque,
      can_rx_frames,
      _can_tx_frames,
      camera_frames,
      camera_latency_ms,
      gps_satellites,
      gps_horizontal_error_m,
      driver_override,
      can_state,
      camera_state,
      gps_state,
      _ready_services,
      degraded_services,
      failed_services,
      note
    ] = String.split(row, "|", parts: 21)

    degraded = String.to_integer(degraded_services)
    failed = String.to_integer(failed_services)
    can_rx = String.to_integer(can_rx_frames)
    camera = String.to_integer(camera_frames)
    camera_latency = String.to_integer(camera_latency_ms)
    gps_sats = String.to_integer(gps_satellites)
    gps_error = String.to_float(gps_horizontal_error_m)
    degraded_stream = Enum.any?([can_state, camera_state, gps_state], &(&1 == "degraded"))
    failed_stream = Enum.any?([can_state, camera_state, gps_state], &(&1 == "failed"))

    summary
    |> Map.update!(:ticks, &(&1 + 1))
    |> Map.update!(:speed_sum, &(&1 + String.to_float(speed_mps)))
    |> Map.update!(:max_brake, &max(&1, String.to_float(brake_percent)))
    |> increment_if(driver_override == "true", :override_ticks)
    |> put_min(:min_can_rx_frames, can_rx)
    |> put_min(:min_camera_frames, camera)
    |> Map.put(:max_camera_latency_ms, max(summary.max_camera_latency_ms, camera_latency))
    |> put_min(:min_gps_satellites, gps_sats)
    |> Map.put(:max_gps_horizontal_error_m, max(summary.max_gps_horizontal_error_m, gps_error))
    |> increment_if(degraded_stream, :degraded_stream_ticks)
    |> increment_if(failed_stream, :failed_stream_ticks)
    |> Map.put(:peak_degraded_services, max(summary.peak_degraded_services, degraded))
    |> Map.put(:peak_failed_services, max(summary.peak_failed_services, failed))
    |> maybe_add_note(degraded > 0 or failed > 0 or degraded_stream or failed_stream, note)
  end

  defp increment_if(summary, true, key), do: Map.update!(summary, key, &(&1 + 1))
  defp increment_if(summary, false, _key), do: summary

  defp put_min(summary, key, value) do
    Map.update!(summary, key, fn
      nil -> value
      current -> min(current, value)
    end)
  end

  defp maybe_add_note(summary, true, note),
    do: Map.update!(summary, :anomaly_notes, &MapSet.put(&1, note))

  defp maybe_add_note(summary, false, _note), do: summary

  defp render(summary) do
    avg_speed =
      if summary.ticks == 0 do
        0.0
      else
        summary.speed_sum / summary.ticks
      end

    IO.puts("ticks=#{summary.ticks}")
    IO.puts("avg_speed_mps=#{Float.round(avg_speed, 2)}")
    IO.puts("max_brake_percent=#{Float.round(summary.max_brake, 2)}")
    IO.puts("override_ticks=#{summary.override_ticks}")
    IO.puts("min_can_rx_frames=#{summary.min_can_rx_frames || 0}")
    IO.puts("min_camera_frames=#{summary.min_camera_frames || 0}")
    IO.puts("max_camera_latency_ms=#{summary.max_camera_latency_ms}")
    IO.puts("min_gps_satellites=#{summary.min_gps_satellites || 0}")
    IO.puts("max_gps_horizontal_error_m=#{Float.round(summary.max_gps_horizontal_error_m, 2)}")
    IO.puts("degraded_stream_ticks=#{summary.degraded_stream_ticks}")
    IO.puts("failed_stream_ticks=#{summary.failed_stream_ticks}")
    IO.puts("peak_degraded_services=#{summary.peak_degraded_services}")
    IO.puts("peak_failed_services=#{summary.peak_failed_services}")

    notes =
      summary.anomaly_notes
      |> MapSet.to_list()
      |> Enum.sort()
      |> Enum.join(",")

    IO.puts("anomaly_notes=#{notes}")
  end

  defp input_stream do
    case System.argv() do
      [path] -> File.stream!(path, [], :line)
      [] -> IO.stream(:stdio, :line)
      _ -> raise("usage: elixir tools/elixir/telemetry_summary.exs [trace_path]")
    end
  end
end

OpenpilotZig.TelemetrySummary.main()
