defmodule OpenpilotZig.DocSync do
  @generated_docs [
    "docs/ledger.md",
    "docs/hyperdata.json"
  ]

  @source_docs [
    "readme.md",
    "progress.md",
    "docs/architecture.md",
    "docs/roadmap.md",
    "docs/source-map.md"
  ]

  def main do
    repo_root = Path.expand("../..", __DIR__)
    generated_on = cmd!(repo_root, "date", ["+%F"])

    repo = %{
      branch: cmd!(repo_root, "git", ["branch", "--show-current"]),
      milestone_tags: lines(cmd!(repo_root, "git", ["tag", "--list", "milestone/*", "--sort=creatordate"])),
      all_tags: lines(cmd!(repo_root, "git", ["tag", "--list", "--sort=creatordate"]))
    }

    runtime = %{
      overview: cmd!(repo_root, "zig", ["build", "run", "--", "overview"]),
      launch_plan: cmd!(repo_root, "zig", ["build", "run", "--", "launch-plan"])
    }

    validation = %{
      sim_telemetry:
        repo_root
        |> cmd!("zig", ["build", "run", "--", "simulate-trace", "tools/scenarios/virtual_commute.csv"])
        |> summarize_trace!(repo_root, "telemetry-trace.txt", "tools/elixir/telemetry_summary.exs")
        |> parse_summary(),
      playback_summary:
        repo_root
        |> cmd!("zig", ["build", "run", "--", "playback-trace", "tools/scenarios/virtual_commute.csv"])
        |> summarize_trace!(repo_root, "playback-trace.txt", "tools/elixir/playback_summary.exs")
        |> parse_summary(),
      message_bus_summary:
        repo_root
        |> cmd!("zig", ["build", "run", "--", "message-bus-trace", "tools/scenarios/virtual_commute.csv"])
        |> summarize_trace!(repo_root, "message-bus-trace.txt", "tools/elixir/message_bus_summary.exs")
        |> parse_summary(),
      schema_summary:
        repo_root
        |> cmd!("zig", ["build", "run", "--", "playback-schema-trace", "tools/scenarios/virtual_commute.csv"])
        |> summarize_trace!(repo_root, "schema-trace.txt", "tools/elixir/schema_summary.exs")
        |> parse_summary(),
      dashboard_summary:
        cmd!(repo_root, "bun", ["tools/bun/sim_dashboard.ts", "--summary", "tools/scenarios/virtual_commute.csv"])
        |> parse_summary(),
      production_summary:
        cmd!(repo_root, "bun", ["tools/bun/production_verify.ts", "tools/scenarios/virtual_commute.csv"])
        |> parse_summary(),
      replay_summary:
        repo_root
        |> cmd!("zig", ["build", "run", "--", "replay-trace", "tools/scenarios/virtual_commute.csv"])
        |> summarize_trace!(repo_root, "replay-trace.txt", "tools/elixir/replay_summary.exs")
        |> parse_summary()
    }

    documentation_headings =
      @source_docs
      |> Enum.map(fn path -> {path, extract_headings(repo_root, path)} end)
      |> Enum.into(%{})

    ledger =
      render_ledger(%{
        generated_on: generated_on,
        repo: repo,
        runtime: runtime,
        validation: validation,
        documentation_headings: documentation_headings
      })

    hyperdata = %{
      generated_on: generated_on,
      repository: %{
        branch: repo.branch,
        milestone_tags: repo.milestone_tags,
        all_tags: repo.all_tags
      },
      runtime: %{
        overview: runtime.overview,
        launch_plan: runtime.launch_plan
      },
      validation: validation,
      documentation: %{
        source_docs: @source_docs,
        generated_docs: @generated_docs,
        headings: documentation_headings
      }
    }

    File.write!(Path.join(repo_root, "docs/ledger.md"), ledger)
    File.write!(Path.join(repo_root, "docs/hyperdata.json"), encode_json(hyperdata))
  end

  defp cmd!(repo_root, command, args) do
    {output, status} = System.cmd(command, args, cd: repo_root, stderr_to_stdout: true)

    if status != 0 do
      raise """
      command failed: #{command} #{Enum.join(args, " ")}
      #{output}
      """
    end

    String.trim_trailing(output)
  end

  defp summarize_trace!(trace, repo_root, filename, script_path) do
    temp_dir = Path.join(repo_root, ".zig-cache/doc-sync")
    File.mkdir_p!(temp_dir)

    trace_path = Path.join(temp_dir, filename)
    File.write!(trace_path, trace)

    {output, status} =
      System.cmd("elixir", [script_path, trace_path], cd: repo_root, stderr_to_stdout: true)

    if status != 0 do
      raise """
      elixir pipeline failed for #{script_path}
      #{output}
      """
    end

    String.trim_trailing(output)
  end

  defp parse_summary(output) do
    output
    |> lines()
    |> Enum.map(fn line ->
      [key, value] = String.split(line, "=", parts: 2)
      {key, parse_value(key, value)}
    end)
    |> Enum.into(%{})
  end

  defp parse_value(key, value) when key in ["anomaly_notes", "live_modes", "notable_notes", "notable_scenes", "risk_states", "runtime_live_topics", "runtime_risk_states", "services"] do
    if value == "" do
      []
    else
      String.split(value, ",", trim: true)
    end
  end

  defp parse_value(_key, value) do
    cond do
      Regex.match?(~r/^-?\d+$/, value) -> String.to_integer(value)
      Regex.match?(~r/^-?\d+\.\d+$/, value) -> String.to_float(value)
      value == "true" -> true
      value == "false" -> false
      true -> value
    end
  end

  defp extract_headings(repo_root, path) do
    repo_root
    |> Path.join(path)
    |> File.stream!([], :line)
    |> Stream.map(&String.trim_trailing/1)
    |> Stream.filter(&String.starts_with?(&1, "#"))
    |> Enum.to_list()
  end

  defp render_ledger(assigns) do
    """
    # Ledger

    Generated on: #{assigns.generated_on}

    ## Table Of Contents

    1. [Repository State](#repository-state)
    2. [Runtime Overview](#runtime-overview)
    3. [Launch Plan](#launch-plan)
    4. [Validation Summaries](#validation-summaries)
    5. [Production Verification](#production-verification)
    6. [Documentation Headings](#documentation-headings)
    7. [Tags](#tags)

    ## Repository State

    - branch: `#{assigns.repo.branch}`
    - generated docs: `docs/ledger.md`, `docs/hyperdata.json`

    ## Runtime Overview

    ```text
    #{assigns.runtime.overview}
    ```

    ## Launch Plan

    ```text
    #{assigns.runtime.launch_plan}
    ```

    ## Validation Summaries

    ### Simulator Telemetry

    ```text
    #{render_summary(assigns.validation.sim_telemetry)}
    ```

    ### Payload Playback

    ```text
    #{render_summary(assigns.validation.playback_summary)}
    ```

    ### Runtime Message Bus

    ```text
    #{render_summary(assigns.validation.message_bus_summary)}
    ```

    ### Playback Schema

    ```text
    #{render_summary(assigns.validation.schema_summary)}
    ```

    ### Dashboard Snapshot

    ```text
    #{render_summary(assigns.validation.dashboard_summary)}
    ```

    ### Replay Summary

    ```text
    #{render_summary(assigns.validation.replay_summary)}
    ```

    ## Production Verification

    ```text
    #{render_summary(assigns.validation.production_summary)}
    ```

    ## Documentation Headings

    #{render_headings(assigns.documentation_headings)}

    ## Tags

    ### Milestones

    #{render_bullets(assigns.repo.milestone_tags)}

    ### All Tags

    #{render_bullets(assigns.repo.all_tags)}
    """
  end

  defp render_summary(summary) do
    summary
    |> Enum.sort_by(fn {key, _value} -> key end)
    |> Enum.map_join("\n", fn {key, value} ->
      rendered =
        cond do
          is_list(value) -> Enum.join(value, ",")
          true -> to_string(value)
        end

      "#{key}=#{rendered}"
    end)
  end

  defp render_headings(headings_by_file) do
    headings_by_file
    |> Enum.sort_by(fn {path, _headings} -> path end)
    |> Enum.map_join("\n\n", fn {path, headings} ->
      bullets =
        headings
        |> Enum.map_join("\n", fn heading -> "- `#{heading}`" end)

      "### `#{path}`\n\n#{bullets}"
    end)
  end

  defp render_bullets([]), do: "- none"
  defp render_bullets(items), do: Enum.map_join(items, "\n", &"- `#{&1}`")

  defp encode_json(value), do: encode_json(value, 0)

  defp encode_json(map, depth) when is_map(map) do
    entries =
      map
      |> Enum.sort_by(fn {key, _value} -> to_string(key) end)
      |> Enum.map(fn {key, value} ->
        indent(depth + 1) <> encode_json(to_string(key), depth + 1) <> ": " <> encode_json(value, depth + 1)
      end)

    "{\n" <> Enum.join(entries, ",\n") <> "\n" <> indent(depth) <> "}"
  end

  defp encode_json(list, depth) when is_list(list) do
    if Enum.empty?(list) do
      "[]"
    else
      entries =
        Enum.map(list, fn value ->
          indent(depth + 1) <> encode_json(value, depth + 1)
        end)

      "[\n" <> Enum.join(entries, ",\n") <> "\n" <> indent(depth) <> "]"
    end
  end

  defp encode_json(value, _depth) when is_binary(value) do
    "\"" <> escape_json(value) <> "\""
  end

  defp encode_json(value, _depth) when is_integer(value) or is_float(value) do
    to_string(value)
  end

  defp encode_json(true, _depth), do: "true"
  defp encode_json(false, _depth), do: "false"
  defp encode_json(nil, _depth), do: "null"

  defp escape_json(value) do
    value
    |> String.replace("\\", "\\\\")
    |> String.replace("\"", "\\\"")
    |> String.replace("\n", "\\n")
    |> String.replace("\r", "\\r")
    |> String.replace("\t", "\\t")
  end

  defp indent(depth), do: String.duplicate("  ", depth)

  defp lines(""), do: []

  defp lines(output) do
    output
    |> String.split("\n", trim: true)
    |> Enum.map(&String.trim/1)
  end
end

OpenpilotZig.DocSync.main()
