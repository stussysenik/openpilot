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
         "tick_ms|speed_mps|target_speed_mps|accel_mps2|brake_percent|steering_torque|can_ok|camera_ok|gps_ok|driver_override|ready_services|degraded_services|failed_services|note"
       ),
       do: :ok

  defp verify_header!(header), do: raise("unexpected trace header: #{header}")

  defp initial_summary do
    %{
      ticks: 0,
      speed_sum: 0.0,
      max_brake: 0.0,
      override_ticks: 0,
      camera_fault_ticks: 0,
      gps_fault_ticks: 0,
      can_fault_ticks: 0,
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
      _accel_mps2,
      brake_percent,
      _steering_torque,
      can_ok,
      camera_ok,
      gps_ok,
      driver_override,
      _ready_services,
      degraded_services,
      failed_services,
      note
    ] = String.split(row, "|", parts: 14)

    degraded = String.to_integer(degraded_services)
    failed = String.to_integer(failed_services)

    summary
    |> Map.update!(:ticks, &(&1 + 1))
    |> Map.update!(:speed_sum, &(&1 + String.to_float(speed_mps)))
    |> Map.update!(:max_brake, &max(&1, String.to_float(brake_percent)))
    |> increment_if(driver_override == "true", :override_ticks)
    |> increment_if(camera_ok == "false", :camera_fault_ticks)
    |> increment_if(gps_ok == "false", :gps_fault_ticks)
    |> increment_if(can_ok == "false", :can_fault_ticks)
    |> Map.put(:peak_degraded_services, max(summary.peak_degraded_services, degraded))
    |> Map.put(:peak_failed_services, max(summary.peak_failed_services, failed))
    |> maybe_add_note(degraded > 0 or failed > 0, note)
  end

  defp increment_if(summary, true, key), do: Map.update!(summary, key, &(&1 + 1))
  defp increment_if(summary, false, _key), do: summary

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
    IO.puts("camera_fault_ticks=#{summary.camera_fault_ticks}")
    IO.puts("gps_fault_ticks=#{summary.gps_fault_ticks}")
    IO.puts("can_fault_ticks=#{summary.can_fault_ticks}")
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
