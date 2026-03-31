defmodule OpenpilotZig.ServiceStub do
  def main(args) do
    case args do
      [service_id, mode, phase] ->
        emit(service_id, mode, phase)

      _ ->
        IO.puts(:stderr, "usage: elixir tools/elixir/service_stub.exs <service_id> <ok|fail> <phase>")
        System.halt(64)
    end
  end

  defp emit(service_id, "ok", phase) do
    IO.puts("service=#{service_id}")
    IO.puts("phase=#{phase}")
    IO.puts("status=ready")
    IO.puts("mode=ok")
  end

  defp emit(service_id, "fail", phase) do
    IO.puts("service=#{service_id}")
    IO.puts("phase=#{phase}")
    IO.puts("status=failed")
    IO.puts("mode=fail")
    IO.puts(:stderr, "simulated failure for #{service_id} in #{phase}")
    System.halt(17)
  end

  defp emit(_service_id, mode, _phase) do
    IO.puts(:stderr, "unexpected mode #{mode}")
    System.halt(65)
  end
end

OpenpilotZig.ServiceStub.main(System.argv())
