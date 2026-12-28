defmodule Orbital.Bench.AttitudeBaseline do
  @moduledoc false
  alias Orbital.Attitude.Baseline.Scenarios
  alias Orbital.Attitude.Dynamics
  alias Orbital.Bench.AttitudeTrial
  alias Orbital.Studies.Checkpoint.Implementation

  # Installations are immutable for the lifetime of the benchmark VM.
  def identity do
    case :persistent_term.get(__MODULE__, nil) do
      nil ->
        {:ok, implementation} = Implementation.fingerprint(Dynamics)
        true = Map.has_key?(implementation["native"], "orbital_attitude/dynamics.so")

        build = %{
          "implementation" => implementation,
          "revision" => System.get_env("ATTITUDE_REVISION") || revision(),
          "scenarios" => Base.encode16(Scenarios.module_info(:md5)),
          "adapter" => Base.encode16(__MODULE__.module_info(:md5)),
          "trial" => Base.encode16(AttitudeTrial.module_info(:md5))
        }

        :persistent_term.put(__MODULE__, build)
        build

      build ->
        build
    end
  end

  defp revision do
    {revision, 0} = System.cmd("git", ["rev-parse", "HEAD"])
    String.trim(revision)
  end

  def run(pools, kind, count, opts \\ []) when count > 0 do
    AttitudeTrial.run(
      pools,
      __MODULE__,
      {kind, count, Scenarios.seed()},
      Enum.to_list(0..(count - 1)),
      opts
    )
  end

  def deliver(owner, message), do: send(owner, message)

  def execute({kind, count, seed}, index) do
    {model, initial, opts} =
      case kind do
        :short -> Scenarios.acquisition(index, seed)
        :day -> Scenarios.nadir(index, count, 86_400, false)
        :history -> Scenarios.nadir(index, count, 86_400, true)
      end

    case Dynamics.propagate(model, initial, opts) do
      {:ok, result} -> {:ok, Map.delete(result, :timings_us), result.timings_us}
      {:error, reason} -> {:scenario_error, {:error, reason}, %{}}
    end
  end

  def with_workers(:local, fun), do: supervised([node()], fun)
  def with_workers(:peers, fun), do: with_workers(2, fun)
  def with_workers(nodes, fun) when is_list(nodes), do: supervised(nodes, fun)

  def with_workers(n, fun) when is_integer(n) and n > 0 do
    started = not Node.alive?()

    if started do
      {_, 0} = System.cmd("epmd", ["-daemon"])
      {:ok, _} = Node.start(:"attitude_baseline_#{System.pid()}@127.0.0.1", :longnames)
    end

    try do
      peers(n, [], fun)
    after
      if started, do: Node.stop()
    end
  end

  defp peers(0, nodes, fun), do: supervised(nodes, fun)

  defp peers(n, nodes, fun) do
    {:ok, pid, target} =
      :peer.start_link(%{
        name: :peer.random_name(),
        host: ~c"127.0.0.1",
        longnames: true,
        connection: :standard_io,
        peer_down: :continue,
        # Inherited ERL_FLAGS affect actual scheduler counts. See dev/attitude_trial.md.
        args: [
          ~c"+S",
          ~c"4:4",
          ~c"+SDcpu",
          ~c"4",
          ~c"-setcookie",
          Atom.to_charlist(Node.get_cookie())
        ]
      })

    try do
      :ok = :erpc.call(target, :code, :add_paths, [:code.get_path()])
      {:ok, _} = :erpc.call(target, Application, :ensure_all_started, [:orbital_attitude])
      peers(n - 1, [target | nodes], fun)
    after
      :peer.stop(pid)
    end
  end

  defp supervised(nodes, fun) do
    pools = Enum.map(nodes, &:erpc.call(&1, __MODULE__, :pool, []))

    try do
      fun.(pools)
    after
      for pool <- pools, node(pool) in [node() | Node.list()] do
        try do
          Supervisor.stop(pool)
        catch
          :exit, _ -> :ok
        end
      end
    end
  end

  def pool do
    identity()
    {:ok, pid} = Task.Supervisor.start_link()
    Process.unlink(pid)
    pid
  end
end
