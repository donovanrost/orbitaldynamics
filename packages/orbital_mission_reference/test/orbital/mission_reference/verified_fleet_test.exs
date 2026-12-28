defmodule Orbital.MissionReference.VerifiedFleetTest do
  use ExUnit.Case, async: false
  alias Orbital.MissionAnalysis.Admission
  alias Orbital.MissionReference.{Attitude.Reference, ConstellationScaling}

  defp budget(n),
    do: %Admission{
      workers: n,
      spacecraft_work: 1_000_000,
      batch_work: 100_000,
      retained_bytes: 16_000_000,
      result_bytes: 8_000_000,
      spool_bytes: 16_000_000,
      opportunity_spool_bytes: 16_000_000,
      output_bytes: 32_000_000,
      replay_evaluations: 2_000_000
    }

  defp run(m, s, b, nodes, force \\ false) do
    demand =
      if hd(m["requests"])["model"] == "imaging",
        do: %{"demand_s" => 40, "priority" => 1},
        else: %{"service" => %{"kind" => "time_at_target", "seconds" => 40}, "priority" => 1}

    sites = Map.new(m["requests"], &{&1["target"]["id"], demand})

    Reference.run_profiled(m, s,
      include_samples: false,
      refined_screen: true,
      discovery_sink: :summary,
      verification_sink: :compact_replay,
      admission: b,
      discovery_nodes: nodes,
      shared_demand: %{mode: :bounded, sites: sites, site_change_s: 2, force_recompute: force}
    )
  end

  test "bounded scheduling rejects additive requests before discovery" do
    {m, s} = ConstellationScaling.clustered_inputs!(6)

    assert {:error,
            {:invalid_mission_analysis, "additive site service requires the global planner"}} =
             run(m, s, budget(2), [node()])
  end

  test "ordered commits preserve verified bookings and capped demand across worker counts" do
    {m, s} = ConstellationScaling.clustered_inputs!(6)

    {m, s} = Orbital.MissionReference.ClusteredImagingFixture.transform(m, s)

    results =
      for n <- [1, 2, 4] do
        {:ok, r, t} = run(m, s, budget(n), [node()])
        assert r["format"] == "verified_fleet_summary.v1"
        assert r["activities"] != []
        assert Enum.all?(r["activities"], &(&1["endpoint_evaluation_count"] == 2))
        assert Enum.all?(r["demand"]["credited_s"], fn {_, seconds} -> seconds <= 40 end)

        assert Enum.sum(Map.values(r["demand"]["delivered_s"])) ==
                 Enum.sum(for a <- r["activities"], do: a["ends_at_s"] - a["starts_at_s"])

        assert t["peak_retained_bytes"] <= t["cumulative_retained_bytes"]
        assert t["committed_proposals"] == length(m["assets"])
        assert Enum.map(r["assets"], & &1["asset_id"]) == Enum.map(m["assets"], & &1["id"])

        assert t["discarded_proposals"] ==
                 t["stale_retries"] +
                   Map.get(t["committed_attempt_timings_ms"], "stale_early_replans", 0)

        if n == 1, do: assert(t["discarded_proposals"] == 0)
        r
      end

    assert [expected] = Enum.uniq(results)
    assert {:ok, ^expected, _} = run(m, s, budget(2), [node()], true)

    for n <- [1, 4] do
      assert {:error,
              {:admission_rejected,
               %{budget: :replay_evaluations, stage: :replay, required: 2, limit: 1}}} =
               run(m, s, %{budget(n) | replay_evaluations: 1}, [node()])
    end
  end

  @tag :integration
  test "loopback worker verifies the same full timelines as the coordinator" do
    {m, s} = ConstellationScaling.clustered_inputs!(6)

    if !Node.alive?() do
      # Starting distribution inside an existing VM does not launch the port mapper.
      epmd = System.find_executable("epmd") || Path.join([:code.root_dir(), "bin", "epmd"])
      {_, 0} = System.cmd(epmd, ["-address", "127.0.0.1", "-daemon"])
      {:ok, _} = Node.start(:"verified_fleet_test@127.0.0.1", :longnames)
    end

    {:ok, p, peer} =
      :peer.start_link(%{
        name: :verified_fleet_peer,
        host: ~c"127.0.0.1",
        longnames: true,
        connection: :standard_io,
        args: [~c"+S", ~c"2:2", ~c"-setcookie", Atom.to_charlist(Node.get_cookie())]
      })

    try do
      :ok = :erpc.call(peer, :code, :add_paths, [:code.get_path()])
      {:ok, _} = :erpc.call(peer, Application, :ensure_all_started, [:orbital_mission_reference])
      global = [include_samples: false, refined_screen: true, discovery_sink: :summary]

      expected =
        Reference.run!(m, s, global ++ [discovery_workers: 1, sparse_grid_budget: 2_000_000])

      # The peer has its own VM. Count the bounds resolutions there to catch a
      # change that sends prebuilt screens instead of projecting portable anchors.
      screen = Orbital.MissionReference.ReferenceResolution.RefinedScreen
      ^screen = :erpc.call(peer, Code, :ensure_loaded!, [screen])
      resolve = {screen, :resolve_bounds, 2}
      1 = :erpc.call(peer, :erlang, :trace_pattern, [resolve, true, [:local, :call_count]])

      assert expected ==
               Reference.run!(
                 m,
                 s,
                 global ++ [admission: budget(4), discovery_nodes: [node(), peer]]
               )

      assert {:call_count, 3} == :erpc.call(peer, :erlang, :trace_info, [resolve, :call_count])
      :erpc.call(peer, :erlang, :trace_pattern, [resolve, false, [:local, :call_count]])

      sites =
        Map.new(
          m["requests"],
          &{&1["target"]["id"],
           %{"priority" => 1, "service" => %{"kind" => "time_at_target", "seconds" => 40}}}
        )

      shared = Keyword.put(global, :shared_demand, %{sites: sites, site_change_s: 2, workers: 4})

      control =
        Reference.run!(m, s, shared ++ [admission: budget(4), discovery_nodes: [node()]])

      assert control ==
               Reference.run!(
                 m,
                 s,
                 shared ++ [admission: budget(4), discovery_nodes: [node(), peer]]
               )

      {m, s} = Orbital.MissionReference.ClusteredImagingFixture.transform(m, s)
      {:ok, local, _} = run(m, s, budget(2), [node()])
      assert {:ok, ^local, distributed} = run(m, s, budget(2), [node(), peer])
      assert distributed["lease_grants"] > 0
      assert distributed["lease_grants"] < distributed["replay_evaluations"]

      assert {:error,
              {:admission_rejected, %{budget: :replay_evaluations, required: 2, limit: 1}}} =
               run(m, s, %{budget(2) | replay_evaluations: 1}, [node(), peer])
    after
      :peer.stop(p)
    end
  end
end
