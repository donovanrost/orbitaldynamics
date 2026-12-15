defmodule Orbital.MissionAnalysis.Scratch do
  @moduledoc false
  def with_directory(prefix, fun) when is_binary(prefix) and is_function(fun, 2) do
    path =
      Path.join(
        System.tmp_dir!(),
        prefix <> Base.url_encode64(:crypto.strong_rand_bytes(18))
      )

    caller = self()

    {keeper, monitor} =
      spawn_monitor(fn ->
        watched = Process.monitor(caller)
        File.mkdir!(path)
        {:ok, supervisor} = Task.Supervisor.start_link()
        send(caller, {self(), :ready, supervisor})

        receive do
          {:DOWN, ^watched, :process, ^caller, _} -> :ok
          {^caller, :release} -> :ok
        end

        Supervisor.stop(supervisor)
        File.rm_rf!(path)
      end)

    supervisor =
      receive do
        {^keeper, :ready, supervisor} -> supervisor
        {:DOWN, ^monitor, :process, ^keeper, reason} -> exit(reason)
      end

    try do
      fun.(path, supervisor)
    catch
      kind, error ->
        stack = __STACKTRACE__
        release(caller, keeper, monitor)
        :erlang.raise(kind, error, stack)
    else
      result ->
        case release(caller, keeper, monitor) do
          :normal -> result
          reason -> exit(reason)
        end
    end
  end

  defp release(caller, keeper, monitor) do
    send(keeper, {caller, :release})

    receive do
      {:DOWN, ^monitor, :process, ^keeper, reason} -> reason
    end
  end
end
