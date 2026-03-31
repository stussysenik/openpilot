defmodule OpenpilotZig.SchemaSummary do
  def main do
    lines =
      input_stream()
      |> Stream.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    case lines do
      [] ->
        IO.puts("no schema trace input")

      [header | rows] ->
        verify_header!(header)
        summary = Enum.reduce(rows, initial_summary(), &accumulate/2)
        render(summary)
    end
  end

  defp verify_header!(
         "tick_ms|car_speed_mps|requested_speed_mps|effective_speed_mps|can_rx_frames|can_tx_frames|can_state|requested_curvature|effective_curvature|lane_confidence|lead_distance_m|accel_mps2|brake_percent|steering_torque|driver_override|guardrail|camera_width|camera_height|camera_state|gps_satellites|gps_error_m|gps_state|note"
       ),
       do: :ok

  defp verify_header!(header), do: raise("unexpected schema header: #{header}")

  defp initial_summary do
    %{
      ticks: 0,
      max_speed_guardrail_delta_mps: 0.0,
      max_curvature_guardrail_delta: 0.0,
      override_ticks: 0,
      guardrail_ticks: 0,
      degraded_can_ticks: 0,
      failed_device_ticks: 0,
      min_lane_confidence: nil,
      min_camera_width: nil,
      max_gps_error_m: 0.0,
      notable_notes: MapSet.new()
    }
  end

  defp accumulate(row, summary) do
    [
      _tick_ms,
      _car_speed_mps,
      requested_speed_mps,
      effective_speed_mps,
      _can_rx_frames,
      _can_tx_frames,
      can_state,
      requested_curvature,
      effective_curvature,
      lane_confidence,
      _lead_distance_m,
      _accel_mps2,
      _brake_percent,
      _steering_torque,
      driver_override,
      guardrail,
      camera_width,
      _camera_height,
      camera_state,
      _gps_satellites,
      gps_error_m,
      gps_state,
      note
    ] = String.split(row, "|", parts: 23)

    speed_delta = abs(String.to_float(requested_speed_mps) - String.to_float(effective_speed_mps))
    curvature_delta = abs(String.to_float(requested_curvature) - String.to_float(effective_curvature))
    lane = String.to_float(lane_confidence)
    width = String.to_integer(camera_width)
    gps_error = String.to_float(gps_error_m)
    failed_device? = Enum.any?([can_state, camera_state, gps_state], &(&1 == "failed"))
    notable? = guardrail == "true" or failed_device? or can_state != "nominal"

    summary
    |> Map.update!(:ticks, &(&1 + 1))
    |> Map.put(:max_speed_guardrail_delta_mps, max(summary.max_speed_guardrail_delta_mps, speed_delta))
    |> Map.put(:max_curvature_guardrail_delta, max(summary.max_curvature_guardrail_delta, curvature_delta))
    |> increment_if(driver_override == "true", :override_ticks)
    |> increment_if(guardrail == "true", :guardrail_ticks)
    |> increment_if(can_state == "degraded", :degraded_can_ticks)
    |> increment_if(failed_device?, :failed_device_ticks)
    |> put_min(:min_lane_confidence, lane)
    |> put_min(:min_camera_width, width)
    |> Map.put(:max_gps_error_m, max(summary.max_gps_error_m, gps_error))
    |> maybe_add_note(notable?, note)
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
    do: Map.update!(summary, :notable_notes, &MapSet.put(&1, note))

  defp maybe_add_note(summary, false, _note), do: summary

  defp render(summary) do
    IO.puts("ticks=#{summary.ticks}")
    IO.puts("max_speed_guardrail_delta_mps=#{Float.round(summary.max_speed_guardrail_delta_mps, 2)}")
    IO.puts("max_curvature_guardrail_delta=#{Float.round(summary.max_curvature_guardrail_delta, 3)}")
    IO.puts("override_ticks=#{summary.override_ticks}")
    IO.puts("guardrail_ticks=#{summary.guardrail_ticks}")
    IO.puts("degraded_can_ticks=#{summary.degraded_can_ticks}")
    IO.puts("failed_device_ticks=#{summary.failed_device_ticks}")
    IO.puts("min_lane_confidence=#{Float.round(summary.min_lane_confidence || 0.0, 2)}")
    IO.puts("min_camera_width=#{summary.min_camera_width || 0}")
    IO.puts("max_gps_error_m=#{Float.round(summary.max_gps_error_m, 2)}")

    notes =
      summary.notable_notes
      |> MapSet.to_list()
      |> Enum.sort()
      |> Enum.join(",")

    IO.puts("notable_notes=#{notes}")
  end

  defp input_stream do
    case System.argv() do
      [path] -> File.stream!(path, [], :line)
      [] -> IO.stream(:stdio, :line)
      _ -> raise("usage: elixir tools/elixir/schema_summary.exs [trace_path]")
    end
  end
end

OpenpilotZig.SchemaSummary.main()
