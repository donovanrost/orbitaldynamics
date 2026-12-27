defmodule Orbital.Bench.AttitudeBaseline do
  @moduledoc false
  alias Orbital.Attitude.Baseline.Scenarios
  alias Orbital.Attitude.Dynamics

  def identity do
    {revision, 0} = System.cmd("git", ["rev-parse", "HEAD"])
    nif = Application.app_dir(:orbital_attitude, "priv/dynamics.so")

    %{
      revision: String.trim(revision),
      nif: Base.encode16(:crypto.hash(:sha256, File.read!(nif)), case: :lower),
      scenarios: Base.encode16(Scenarios.module_info(:md5))
    }
  end

  def with_workers(:local, fun), do: supervised([node()], fun)

  def with_workers(:peers, fun) do
    started = not Node.alive?()

    if started do
      {_, 0} = System.cmd("epmd", ["-daemon"])
      {:ok, _} = Node.start(:"attitude_baseline@127.0.0.1", :longnames)
    end

    try do
      peer(fn a -> peer(fn b -> supervised([a, b], fun) end) end)
    after
      if started, do: Node.stop()
    end
  end

  defp peer(fun) do
    {:ok, pid, target} =
      :peer.start_link(%{
        name: :peer.random_name(),
        host: ~c"127.0.0.1",
        longnames: true,
        connection: :standard_io,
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
      fun.(target)
    after
      :peer.stop(pid)
    end
  end

  defp supervised(nodes, fun) do
    expected = identity()

    for target <- nodes do
      ^expected = :erpc.call(target, __MODULE__, :identity, [])
    end

    pools = for target <- nodes, do: :erpc.call(target, __MODULE__, :pool, [])

    try do
      fun.(pools)
    after
      for pool <- pools, do: Supervisor.stop(pool)
    end
  end

  def pool do
    {:ok, pid} = Task.Supervisor.start_link()
    Process.unlink(pid)
    pid
  end

  def run(pools, kind, count) do
    indices = Enum.to_list(0..(count - 1))
    start = now_us()
    # Fixed lanes bound in-flight calls per supervisor independently of completion order.
    lanes = Enum.group_by(indices, &rem(&1, 8))

    rows =
      lanes
      |> Task.async_stream(
        fn {i, lane} ->
          pool = Enum.at(pools, rem(i, length(pools)))
          for index <- lane, do: dispatch(pool, {kind, index, count, Scenarios.seed()})
        end, max_concurrency: 8, timeout: :infinity)
      |> Enum.flat_map(fn {:ok, rows} -> rows end)

    {aggregation, ordered} =
      :timer.tc(fn ->
        sorted = Enum.sort_by(rows, & &1.index)
        ^indices = Enum.map(sorted, & &1.index)

        for row <- sorted do
          true = row.digest == Scenarios.fingerprint(row.result)
          Map.drop(row, [:result])
        end
      end)

    wall = now_us() - start
    latencies = Enum.sort(Enum.map(ordered, & &1.latency_us))

    %{
      rows: ordered,
      wall_us: wall,
      aggregation_us: aggregation,
      per_second: count * 1.0e6 / wall,
      p99_us: Enum.at(latencies, ceil(count * 0.99) - 1)
    }
  end

  defp dispatch(pool, {_, index, _, _} = job) do
    start = now_us()
    task = Task.Supervisor.async_nolink(pool, __MODULE__, :execute, [job])
    reply = Task.await(task, 120_000)
    latency = now_us() - start
    {^index, worker, elapsed, result, digest} = reply
    true = node(pool) == worker

    %{
      index: index,
      worker: worker,
      result: result,
      digest: digest,
      timings_us: result.timings_us,
      latency_us: latency,
      worker_us: elapsed,
      residual_us: latency - elapsed,
      input_bytes: :erlang.external_size(job),
      result_bytes: :erlang.external_size({index, Map.delete(result, :timings_us), digest})
    }
  catch
    :exit, reason -> exit({:scenario_failed, index, reason})
  end

  def execute({kind, index, count, seed}) do
    start = now_us()

    {model, initial, opts} =
      case kind do
        :short -> Scenarios.acquisition(index, seed)
        :day -> Scenarios.nadir(index, count, 86_400, false)
        :history -> Scenarios.nadir(index, count, 86_400, true)
      end

    {:ok, result} = Dynamics.propagate(model, initial, opts)
    digest = Scenarios.fingerprint(result)
    {index, node(), now_us() - start, result, digest}
  end

  defp now_us, do: System.monotonic_time(:microsecond)
end
