defmodule OpenpilotZig.ReplaySummary do
  def main do
    lines =
      input_stream()
      |> Stream.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    case lines do
      [] ->
        IO.puts("no replay trace input")

      [header | rows] ->
        verify_header!(header)
        summary = Enum.reduce(rows, initial_summary(), &accumulate/2)
        render(summary)
    end
  end

  defp verify_header!(
         "tick_ms|risk|speed_mps|target_speed_mps|effective_target_speed_mps|accel_mps2|brake_percent|steering_torque|jerk_mps3|override|guardrail|can_state|camera_state|gps_state|ready_services|degraded_services|failed_services|note"
       ),
       do: :ok

  defp verify_header!(header), do: raise("unexpected replay header: #{header}")

  defp initial_summary do
    %{
      ticks: 0,
      nominal_ticks: 0,
      caution_ticks: 0,
      intervention_ticks: 0,
      override_ticks: 0,
      guardrail_ticks: 0,
      max_brake: 0.0,
      max_abs_jerk: 0.0,
      peak_failed_services: 0,
      notable_notes: MapSet.new()
    }
  end

  defp accumulate(row, summary) do
    [
      _tick_ms,
      risk,
      _speed_mps,
      _target_speed_mps,
      _effective_target_speed_mps,
      _accel_mps2,
      brake_percent,
      _steering_torque,
      jerk_mps3,
      override,
      guardrail,
      _can_state,
      _camera_state,
      _gps_state,
      _ready_services,
      _degraded_services,
      failed_services,
      note
    ] = String.split(row, "|", parts: 18)

    summary
    |> Map.update!(:ticks, &(&1 + 1))
    |> increment_risk(risk)
    |> increment_if(override == "true", :override_ticks)
    |> increment_if(guardrail == "true", :guardrail_ticks)
    |> Map.update!(:max_brake, &max(&1, String.to_float(brake_percent)))
    |> Map.update!(:max_abs_jerk, &max(&1, abs(String.to_float(jerk_mps3))))
    |> Map.put(:peak_failed_services, max(summary.peak_failed_services, String.to_integer(failed_services)))
    |> maybe_add_note(risk != "nominal", note)
  end

  defp increment_risk(summary, "nominal"), do: Map.update!(summary, :nominal_ticks, &(&1 + 1))
  defp increment_risk(summary, "caution"), do: Map.update!(summary, :caution_ticks, &(&1 + 1))
  defp increment_risk(summary, "intervention"), do: Map.update!(summary, :intervention_ticks, &(&1 + 1))
  defp increment_risk(_summary, other), do: raise("unexpected risk #{other}")

  defp increment_if(summary, true, key), do: Map.update!(summary, key, &(&1 + 1))
  defp increment_if(summary, false, _key), do: summary

  defp maybe_add_note(summary, true, note),
    do: Map.update!(summary, :notable_notes, &MapSet.put(&1, note))

  defp maybe_add_note(summary, false, _note), do: summary

  defp render(summary) do
    IO.puts("ticks=#{summary.ticks}")
    IO.puts("nominal_ticks=#{summary.nominal_ticks}")
    IO.puts("caution_ticks=#{summary.caution_ticks}")
    IO.puts("intervention_ticks=#{summary.intervention_ticks}")
    IO.puts("override_ticks=#{summary.override_ticks}")
    IO.puts("guardrail_ticks=#{summary.guardrail_ticks}")
    IO.puts("max_brake_percent=#{Float.round(summary.max_brake, 2)}")
    IO.puts("max_abs_jerk_mps3=#{Float.round(summary.max_abs_jerk, 2)}")
    IO.puts("peak_failed_services=#{summary.peak_failed_services}")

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
      _ -> raise("usage: elixir tools/elixir/replay_summary.exs [trace_path]")
    end
  end
end

OpenpilotZig.ReplaySummary.main()
