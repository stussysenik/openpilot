defmodule OpenpilotZig.MessageBusSummary do
  def main do
    lines =
      input_stream()
      |> Stream.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    case lines do
      [] ->
        IO.puts("no message bus trace input")

      [header | rows] ->
        verify_header!(header)
        summary = Enum.reduce(rows, initial_summary(), &accumulate/2)
        render(summary)
    end
  end

  defp verify_header!(
         "sequence|timestamp_ns|service_id|topic|state|payload_kind|payload_summary"
       ),
       do: :ok

  defp verify_header!(header), do: raise("unexpected message bus header: #{header}")

  defp initial_summary do
    %{
      retained_frames: 0,
      lifecycle_frames: 0,
      schema_frames: 0,
      car_state_frames: 0,
      controls_state_frames: 0,
      device_state_frames: 0,
      live_pose_frames: 0,
      model_v2_frames: 0,
      road_camera_state_frames: 0,
      degraded_frames: 0,
      failed_frames: 0,
      last_sequence: 0,
      services: MapSet.new()
    }
  end

  defp accumulate(row, summary) do
    [
      sequence,
      _timestamp_ns,
      service_id,
      topic,
      state,
      payload_kind,
      _payload_summary
    ] = String.split(row, "|", parts: 7)

    summary
    |> Map.update!(:retained_frames, &(&1 + 1))
    |> increment_if(payload_kind == "hint", :lifecycle_frames)
    |> increment_if(payload_kind != "hint", :schema_frames)
    |> increment_if(topic == "carState", :car_state_frames)
    |> increment_if(topic == "controlsState", :controls_state_frames)
    |> increment_if(topic == "deviceState", :device_state_frames)
    |> increment_if(topic == "livePose", :live_pose_frames)
    |> increment_if(topic == "modelV2", :model_v2_frames)
    |> increment_if(topic == "roadCameraState", :road_camera_state_frames)
    |> increment_if(state == "degraded", :degraded_frames)
    |> increment_if(state == "failed", :failed_frames)
    |> Map.put(:last_sequence, String.to_integer(sequence))
    |> Map.update!(:services, &MapSet.put(&1, service_id))
  end

  defp increment_if(summary, true, key), do: Map.update!(summary, key, &(&1 + 1))
  defp increment_if(summary, false, _key), do: summary

  defp render(summary) do
    IO.puts("retained_frames=#{summary.retained_frames}")
    IO.puts("lifecycle_frames=#{summary.lifecycle_frames}")
    IO.puts("schema_frames=#{summary.schema_frames}")
    IO.puts("car_state_frames=#{summary.car_state_frames}")
    IO.puts("controls_state_frames=#{summary.controls_state_frames}")
    IO.puts("device_state_frames=#{summary.device_state_frames}")
    IO.puts("live_pose_frames=#{summary.live_pose_frames}")
    IO.puts("model_v2_frames=#{summary.model_v2_frames}")
    IO.puts("road_camera_state_frames=#{summary.road_camera_state_frames}")
    IO.puts("degraded_frames=#{summary.degraded_frames}")
    IO.puts("failed_frames=#{summary.failed_frames}")
    IO.puts("last_sequence=#{summary.last_sequence}")

    services =
      summary.services
      |> MapSet.to_list()
      |> Enum.sort()
      |> Enum.join(",")

    IO.puts("services=#{services}")
  end

  defp input_stream do
    case System.argv() do
      [path] -> File.stream!(path, [], :line)
      [] -> IO.stream(:stdio, :line)
      _ -> raise("usage: elixir tools/elixir/message_bus_summary.exs [trace_path]")
    end
  end
end

OpenpilotZig.MessageBusSummary.main()
