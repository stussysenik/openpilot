defmodule OpenpilotZig.PlaybackSummary do
  def main do
    lines =
      input_stream()
      |> Stream.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    case lines do
      [] ->
        IO.puts("no playback trace input")

      [header | rows] ->
        verify_header!(header)
        summary = Enum.reduce(rows, initial_summary(), &accumulate/2)
        render(summary)
    end
  end

  defp verify_header!(
         "tick_ms|can_packet_count|speed_payload|path_payload|actuator_payload|health_payload|frame_id|frame_scene|frame_width|frame_height|lane_confidence|lead_distance_m|exposure_ratio|can_state|camera_state|gps_state|note"
       ),
       do: :ok

  defp verify_header!(header), do: raise("unexpected playback header: #{header}")

  defp initial_summary do
    %{
      ticks: 0,
      total_can_packets: 0,
      zero_packet_ticks: 0,
      reduced_packet_ticks: 0,
      min_lane_confidence: nil,
      min_lead_distance_m: nil,
      max_exposure_ratio: 0.0,
      degraded_camera_ticks: 0,
      failed_can_ticks: 0,
      notable_scenes: MapSet.new()
    }
  end

  defp accumulate(row, summary) do
    [
      _tick_ms,
      can_packet_count,
      _speed_payload,
      _path_payload,
      _actuator_payload,
      _health_payload,
      _frame_id,
      frame_scene,
      _frame_width,
      _frame_height,
      lane_confidence,
      lead_distance_m,
      exposure_ratio,
      can_state,
      camera_state,
      gps_state,
      note
    ] = String.split(row, "|", parts: 17)

    packets = String.to_integer(can_packet_count)
    lane = String.to_float(lane_confidence)
    lead = String.to_float(lead_distance_m)
    exposure = String.to_float(exposure_ratio)
    notable? =
      packets < 4 or can_state != "nominal" or camera_state != "nominal" or gps_state != "nominal"

    summary
    |> Map.update!(:ticks, &(&1 + 1))
    |> Map.update!(:total_can_packets, &(&1 + packets))
    |> increment_if(packets == 0, :zero_packet_ticks)
    |> increment_if(packets > 0 and packets < 4, :reduced_packet_ticks)
    |> put_min(:min_lane_confidence, lane)
    |> put_min(:min_lead_distance_m, lead)
    |> Map.put(:max_exposure_ratio, max(summary.max_exposure_ratio, exposure))
    |> increment_if(camera_state == "degraded", :degraded_camera_ticks)
    |> increment_if(can_state == "failed", :failed_can_ticks)
    |> maybe_add_scene(notable?, "#{frame_scene}:#{note}")
  end

  defp increment_if(summary, true, key), do: Map.update!(summary, key, &(&1 + 1))
  defp increment_if(summary, false, _key), do: summary

  defp put_min(summary, key, value) do
    Map.update!(summary, key, fn
      nil -> value
      current -> min(current, value)
    end)
  end

  defp maybe_add_scene(summary, true, scene),
    do: Map.update!(summary, :notable_scenes, &MapSet.put(&1, scene))

  defp maybe_add_scene(summary, false, _scene), do: summary

  defp render(summary) do
    IO.puts("ticks=#{summary.ticks}")
    IO.puts("total_can_packets=#{summary.total_can_packets}")
    IO.puts("zero_packet_ticks=#{summary.zero_packet_ticks}")
    IO.puts("reduced_packet_ticks=#{summary.reduced_packet_ticks}")
    IO.puts("min_lane_confidence=#{Float.round(summary.min_lane_confidence || 0.0, 2)}")
    IO.puts("min_lead_distance_m=#{Float.round(summary.min_lead_distance_m || 0.0, 2)}")
    IO.puts("max_exposure_ratio=#{Float.round(summary.max_exposure_ratio, 2)}")
    IO.puts("degraded_camera_ticks=#{summary.degraded_camera_ticks}")
    IO.puts("failed_can_ticks=#{summary.failed_can_ticks}")

    scenes =
      summary.notable_scenes
      |> MapSet.to_list()
      |> Enum.sort()
      |> Enum.join(",")

    IO.puts("notable_scenes=#{scenes}")
  end

  defp input_stream do
    case System.argv() do
      [path] -> File.stream!(path, [], :line)
      [] -> IO.stream(:stdio, :line)
      _ -> raise("usage: elixir tools/elixir/playback_summary.exs [trace_path]")
    end
  end
end

OpenpilotZig.PlaybackSummary.main()
