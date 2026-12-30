defmodule Orbital.MissionAnalysis.Resource.SolarWorkersTest do
  use ExUnit.Case, async: false
  alias Orbital.MissionAnalysis.{SolarCases, SolarWorker}

  @tag :integration
  test "ordered scientific rows survive changed placement, worker loss and explicit retry" do
    unless Node.alive?() do
      {_, 0} = System.cmd("epmd", ["-daemon"])
      {:ok, _} = Node.start(:"solar_#{System.pid()}@127.0.0.1", :longnames)
      on_exit(fn -> Node.stop() end)
    end

    build = SolarWorker.identity()
    {a, one} = peer(build)
    {_, two} = peer(build)
    assert one != two
    # At the same epoch on both workers the depth becomes unresolved.
    rows =
      for {x, t} <- [{2, 0}, {2, 1}, {50, 2}, {2, 3}],
          do: SolarCases.input({x, 0, 0}, {1, 0, 0, 0}, t)

    jobs = Enum.with_index([{SolarCases.finite_config(), rows} | SolarCases.cases()])
    local = for {job, i} <- jobs, do: SolarWorker.run(i, job, build)

    assert {0,
            [{:ok, 400.0, _}, {:ok, 400.0, _}, {:unknown, :occultation_depth_order_unresolved}]} =
             hd(local)

    assert Enum.at(rows, 2).epoch_s == 2

    for nodes <- [[one, two], [two, one]] do
      results =
        jobs
        |> Enum.reverse()
        |> Task.async_stream(
          fn {job, i} ->
            :erpc.call(Enum.at(nodes, rem(i, 2)), SolarWorker, :run, [i, job, build])
          end,
          ordered: false,
          max_concurrency: 2
        )
        |> Enum.map(fn {:ok, result} -> result end)

      assert Enum.sort_by(results, &elem(&1, 0)) === local
    end

    {job, 0} = hd(jobs)
    assert {:error, :incompatible_build} = :erpc.call(two, SolarWorker, :run, [0, job, :stale])
    :ok = :peer.stop(a)

    assert catch_error(:erpc.call(one, SolarWorker, :run, [0, job, build])) ==
             {:erpc, :noconnection}

    assert :erpc.call(two, SolarWorker, :run, [0, job, build]) === hd(local)
  end

  defp peer(build) do
    {:ok, pid, target} =
      :peer.start(%{
        name: :peer.random_name(),
        host: ~c"127.0.0.1",
        longnames: true,
        connection: :standard_io,
        args: [~c"+S", ~c"2:2", ~c"-setcookie", Atom.to_charlist(Node.get_cookie())]
      })

    on_exit(fn -> if Process.alive?(pid), do: :peer.stop(pid) end)
    :ok = :erpc.call(target, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :erpc.call(target, Application, :ensure_all_started, [:orbital_mission_analysis])
    ^build = :erpc.call(target, SolarWorker, :identity, [])
    {pid, target}
  end
end
