defmodule SearchReplayTest do
  use ExUnit.Case, async: false
  alias Orbital.Optimization.LocalSearchCertificate
  alias Orbital.Campaign.Planner.PlanSearchTraceSpec
  alias Orbital.Studies.Manifest

  test "manifest expansion binds each grid row to the propagated scenario" do
    path = Path.expand("../studies/raise_apogee_search.json", __DIR__)
    assert {:ok, manifest} = Manifest.from_file(path)
    assert {:ok, decoded} = Manifest.from_map(JSON.decode!(File.read!(path)))
    assert decoded.study.scenarios === manifest.study.scenarios

    expected = [
      {"raise_apogee_1_1", 55.0, 0.005},
      {"raise_apogee_1_2", 55.0, 0.01},
      {"raise_apogee_2_1", 60.0, 0.005},
      {"raise_apogee_2_2", 60.0, 0.01}
    ]

    assert Enum.map(manifest.study.scenarios, fn scenario ->
             [burn] = scenario.maneuvers

             {scenario.id, Orbital.Foundation.Epoch.to_seconds(burn.epoch),
              elem(burn.delta_v_km_s, 1)}
           end) === expected

    assert {:ok, result} = OrbitalDynamics.run_study(manifest.study)
    assert result.errors == []

    assert Enum.map(result.trajectory_results, & &1.scenario_id) ==
             Enum.map(expected, &elem(&1, 0))
  end

  test "scalar replay checks generation and the identities distinguish integer and float" do
    {cert, _} = SearchReplay.certificate(3)
    change = ["search_space", "candidates", Access.at(0), "parameters", "x"]
    changed = put_in(cert, change, 1.0)
    assert changed == cert
    refute changed === cert
    assert {:error, _} = Orbital.Artifact.Catalog.validate(changed)
    assert [_ | _] = LocalSearchCertificate.Spec.semantic_checks(put_in(cert, change, 7), "$")

    trace = SearchReplay.campaign()["optimizer_search_trace"]
    assert [] = PlanSearchTraceSpec.semantic_checks(trace, "$")

    typed =
      update_in(
        trace,
        ["search_result", "alternatives", Access.at(0), "parameters", "target_value_weight"],
        &trunc/1
      )

    assert typed == trace
    refute typed === trace
    assert [_ | _] = PlanSearchTraceSpec.semantic_checks(typed, "$")
    altered = put_in(trace, ["search_result", "neighborhood", "generated_move_count"], 9)
    assert [_ | _] = PlanSearchTraceSpec.semantic_checks(altered, "$")
  end

  test "campaign keeps three tied policies even when both moves round to the seed" do
    trace = SearchReplay.campaign(1.0e-20)["optimizer_search_trace"]
    result = trace["search_result"]
    assert result["selected_id"] == "campaign_policy:seed"
    assert Enum.map(result["alternatives"], & &1["generation_index"]) |> Enum.sort() == [0, 1, 2]
    assert [_] = Enum.uniq_by(result["alternatives"], & &1["parameters"])
    assert [] = PlanSearchTraceSpec.semantic_checks(trace, "$")
  end

  test "bounded generation matches scalar replay on the local VM" do
    assert :ok = SearchReplay.differential()
  end

  @tag :integration
  test "reordered placement and explicit retry publish each search budget once" do
    unless Node.alive?() do
      {_, 0} = System.cmd("epmd", ["-daemon"])
      {:ok, _} = Node.start(:"search_#{System.pid()}@127.0.0.1", :longnames)
      on_exit(fn -> Node.stop() end)
    end

    build = SearchReplay.identity()
    {peer, a} = peer(build)
    {_, b} = peer(build)
    assert node(a) != node(b)

    for worker <- [a, b] do
      assert :ok = :erpc.call(node(worker), SearchReplay, :differential, [], 30_000)
    end

    expected = for budget <- [2, 3], do: SearchReplay.run(budget, nil)
    first = submit(a, 2)
    second = submit(b, 3)
    assert Task.await_many([first, second], 20_000) === expected
    pending = submit(b, 2, self())
    assert_receive {:ready, 2, pid}, 10_000
    later = Task.await(submit(a, 3), 10_000)
    send(pid, :publish)
    assert [Task.await(pending, 10_000), later] === expected
    lost = submit(a, 2, self())
    assert_receive {:ready, 2, _}, 10_000
    :ok = :peer.stop(peer)
    ref = lost.ref
    assert_receive {:DOWN, ^ref, :process, _, _}, 10_000
    refute_received {^ref, _}
    retried = Task.await(submit(b, 2), 10_000)
    results = Enum.sort_by([later, retried], & &1.budget)
    assert results === expected
    assert Enum.sum_by(results, & &1.cert["budget_used"]) == 5
    assert Enum.sum_by(results, & &1.cert["evaluated_count"]) == 5
    assert Enum.map(results, & &1.cert["budget_limited"]) == [true, false]
  end

  defp submit(pid, budget, barrier \\ nil),
    do: Task.Supervisor.async_nolink(pid, SearchReplay, :run, [budget, barrier])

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
    {:ok, _} = :erpc.call(target, Application, :ensure_all_started, [:orbital_dynamics])
    ^build = :erpc.call(target, SearchReplay, :identity, [])
    {pid, :erpc.call(target, MissionReplay.Worker, :start, [])}
  end
end
