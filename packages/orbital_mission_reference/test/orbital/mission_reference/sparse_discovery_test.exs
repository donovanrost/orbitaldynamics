defmodule Orbital.MissionReference.SparseDiscoveryTest do
  use ExUnit.Case, async: true, group: Orbital.MissionReference.FleetReplay.discovery_group()
  alias Orbital.MissionReference.{Attitude.Reference, ConstellationScaling}

  test "streamed anchors preserve epochs across disk blocks and clean up after failure" do
    alias Orbital.MissionReference.{ReferenceResolution, TrajectoryBlocks}
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6)
    level = %{study["resolution_level"] | "sample_step_s" => 7}
    opts = [tracking_lookback_s: 1, time_tolerance_s: 0.1, max_extra_evaluations: 32]
    {:ok, full} = ReferenceResolution.prepare(mission, level, opts, true, true)

    assert_raise RuntimeError, "abort run", fn ->
      TrajectoryBlocks.with_store(fn path ->
        send(self(), {:store, path})
        {:ok, sparse} = ReferenceResolution.prepare(mission, level, opts, true, true, true, path)

        for {a, b} <- Enum.zip(full.assets, sparse.assets) do
          assert length(b.trajectory.states) == 2
          assert hd(a.trajectory.states) == hd(b.trajectory.states)
          assert List.last(a.trajectory.states) == List.last(b.trajectory.states)

          for offset <- [0, 62.75, 63, 63.5, 64, 127.25, 128, 249.9, 250] do
            t = Orbital.Foundation.Epoch.to_seconds(hd(a.trajectory.states).epoch) + offset

            assert full.options[:window_refinement].state_at.(a, t) ==
                     sparse.options[:window_refinement].state_at.(b, t)
          end
        end

        raise "abort run"
      end)
    end

    assert_receive {:store, path}
    refute File.exists?(path)
  end

  test "deferred certificates and portable anchors reproduce eager shards after the store closes" do
    alias Orbital.MissionReference.{ReferenceResolution, TrajectoryBlocks}
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6, 25)
    opts = [tracking_lookback_s: 1, time_tolerance_s: 0.1, max_extra_evaluations: 32]
    controls = [anchor_step_s: 30, coarse_scan_s: 30, time_blocks: true]
    level = study["resolution_level"]

    {asset, scene, query, expected, restore} =
      TrajectoryBlocks.with_store(fn dir ->
        prepare = fn step, controls ->
          ReferenceResolution.prepare(
            mission,
            Map.put(level, "sample_step_s", step),
            opts,
            true,
            true,
            true,
            dir,
            controls
          )
        end

        assert {:error, msg} = prepare.(0.0004, controls)
        assert msg =~ "3000000 output states"
        {:ok, eager} = prepare.(1, controls)

        {:ok, deferred} =
          prepare.(0.0004, Keyword.put(controls, :sparse_grid_budget, 100_000_000))

        asset = hd(deferred.assets)
        scene = deferred.context
        query = Orbital.Foundation.Epoch.to_seconds(hd(asset.trajectory.states).epoch) + 47.125
        policy = deferred.options[:window_refinement]
        base = eager.options[:window_refinement]
        assert length(asset.trajectory.states) == 2

        expected =
          {base.state_at.(asset, query),
           base.screening_state.(base.state_at, scene, asset, :coarse_levels)}

        restore =
          policy.discovery_shard.(
            policy.state_at,
            policy.screening_state,
            scene,
            {:portable, [asset.id]}
          )

        {asset, scene, query, expected, restore}
      end)

    session = :trace.session_create(:portable_bounds, self(), [])
    prepare = {Orbital.Astro.Environment.SourceBoundProvider, :prepare_epoch_sampler, 1}

    try do
      1 = :trace.function(session, prepare, true, [:call_time])

      task =
        Task.async(fn ->
          1 = :trace.process(session, self(), true, [:call])
          {sampler, screen} = restore.()
          :trace.process(session, self(), false, [:call])
          {sampler.(asset, query), screen.(sampler, scene, asset, :coarse_levels)}
        end)

      assert Task.await(task) === expected
      pid = task.pid
      assert {:call_time, [{^pid, 1, _, _}]} = :trace.info(session, prepare, :call_time)
    after
      :trace.session_destroy(session)
    end
  end

  test "daylight exclusions retain every sampled dark epoch across day boundaries and thresholds" do
    alias Orbital.MissionReference.{ReferenceResolution, TrajectoryBlocks}
    alias Orbital.Astro.SphericalScene
    alias Orbital.Foundation.Vector3
    alias Orbital.Reflector.Models.Illumination.Discovery.SiteDarkness
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 1, 1)
    [q] = mission["requests"]
    target = %{q["target"] | "latitude_deg" => 0, "longitude_deg" => 179.99}

    requests =
      for {angle, height} <- [{-18, -0.5}, {0, 9}, {0, 0}, {12, 2}],
          do:
            q
            |> Map.put("target", %{target | "altitude_km" => height})
            |> Map.put("id", "night#{angle}-#{height}")
            |> put_in(["parameters", "maximum_target_sun_elevation_deg"], angle)

    mission = %{
      mission
      | "duration_s" => 86400,
        "requests" => requests
    }

    TrajectoryBlocks.with_store(fn dir ->
      {:ok, p} =
        ReferenceResolution.prepare(
          mission,
          study["resolution_level"],
          [tracking_lookback_s: 1, time_tolerance_s: 0.1, max_extra_evaluations: 32],
          true,
          false,
          true,
          dir,
          anchor_step_s: 30,
          coarse_scan_s: 30
        )

      r = p.options[:window_refinement]

      night =
        r.screening_state.(r.state_at, p.context, nil, :discovery_context)[
          Orbital.Reflector.Models.Illumination
        ]

      [asset] = p.assets
      start = hd(asset.trajectory.states).epoch
      phi = SphericalScene.radians(target["longitude_deg"])

      assert map_size(night) == 3

      for angle <- [-18, 0, 12] do
        spans = Map.fetch!(night, SiteDarkness.key(0, 179.99, angle))
        assert Enum.sum(for {a, b} <- spans, do: b - a) < 80000

        for delta <- 0..86400//137 do
          epoch = Orbital.Foundation.Epoch.add(start, delta)
          {:ok, env} = p.context.environment_provider.at(epoch, p.context.environment_config)
          up = SphericalScene.inertial(env, {:math.cos(phi), :math.sin(phi), 0})

          elevation =
            :math.asin(
              Vector3.dot(
                up,
                Orbital.Foundation.Arguments.unit!(env.sun_direction, "sun")
              )
            ) *
              180 / :math.pi()

          if elevation <= angle do
            assert SiteDarkness.intersect(
                     [
                       {Orbital.Foundation.Epoch.to_seconds(epoch),
                        Orbital.Foundation.Epoch.to_seconds(epoch)}
                     ],
                     spans
                   ) != []
          end
        end
      end
    end)
  end

  test "summary admission charges the same certified intervals as the fine search" do
    alias Orbital.MissionReference.{ReferenceResolution, TrajectoryBlocks}
    alias Orbital.MissionReference.ReferenceResolution.RefinedScreen
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6, 25)
    opts = [tracking_lookback_s: 1, time_tolerance_s: 0.1, max_extra_evaluations: 32]

    TrajectoryBlocks.with_store(fn dir ->
      {:ok, p} =
        ReferenceResolution.prepare(
          mission,
          study["resolution_level"],
          opts,
          true,
          true,
          true,
          dir,
          anchor_step_s: 30,
          coarse_scan_s: 30
        )

      raw = p.options[:window_refinement]
      policy = %{raw | summarize_empty_intervals: true}
      n = policy.minimum_sample_count

      costs =
        for asset <- p.assets, q <- p.requests do
          {:ok, session, _} = q.model.prepare(q, asset.capabilities[q.model], p.context)
          spans = RefinedScreen.candidate_intervals(policy, asset, session, q)

          expected =
            if is_list(spans),
              do: min(n, Enum.sum(for {a, b} <- spans, do: ceil(b - a) + 4)),
              else: n

          charged = RefinedScreen.indexed_samples(policy, asset, q, p.context, 2, n)
          horizon = RefinedScreen.indexed_samples(raw, asset, q, p.context, 2, n)
          assert expected == charged
          {charged, horizon}
        end

      assert Enum.any?(costs, fn {charged, horizon} -> charged < horizon end)
    end)
  end

  test "subinterval certificates at 30-second anchors preserve fine scan opportunities" do
    {mission, study} = Orbital.MissionReference.ShortArcFixture.inputs!()

    opts = [
      anchor_step_s: 30,
      time_blocks: true,
      discovery_sink: :summary,
      refined_screen: true,
      include_samples: false
    ]

    fine = Reference.run!(mission, study, opts)
    coarse = Reference.run!(mission, study, Keyword.put(opts, :coarse_scan_s, 30))
    assert fine["opportunities"] != []

    for key <- ~w(opportunities activities selection_decisions attitude_planning),
        do: assert(fine[key] === coarse[key])
  end

  test "checkpoint replay exactly reproduces dense anchors including a shortened last step" do
    alias Orbital.MissionReference.{ReferenceMission, TrajectoryBlocks}
    {mission, _} = ConstellationScaling.fleet_inputs!("illumination", 1, 1)

    mission = %{
      mission
      | "duration_s" => 407,
        "sample_step_s" => 3,
        "max_step_s" => 1
    }

    TrajectoryBlocks.with_store(fn dir ->
      dense = ReferenceMission.prepare_anchors!(mission, dir)
      compact = ReferenceMission.prepare_anchors!(mission, dir, true)
      [asset] = dense.assets
      a = dense.anchor_tables[asset.id]
      b = compact.anchor_tables[asset.id]
      assert File.stat!(b.path).size < File.stat!(a.path).size
      assert Enum.to_list(TrajectoryBlocks.states(a)) === Enum.to_list(TrajectoryBlocks.states(b))
    end)
  end

  test "one-day streamed reference trajectories retain their exact terminal epoch" do
    alias Orbital.MissionReference.{ReferenceMission, TrajectoryBlocks}
    {mission, _study} = ConstellationScaling.fleet_inputs!("illumination", 1, 1)

    mission = %{
      mission
      | "duration_s" => 86400,
        "sample_step_s" => 1,
        "max_step_s" => 1
    }

    assert_raise ArgumentError, ~r/too many trajectory samples/, fn ->
      ReferenceMission.prepare!(mission)
    end

    TrajectoryBlocks.with_store(fn dir ->
      prepared = ReferenceMission.prepare_anchors!(mission, dir)
      [asset] = prepared.assets
      [first, last] = asset.trajectory.states
      table = prepared.anchor_tables[asset.id]
      assert table.size == 86401

      assert Orbital.Foundation.Epoch.to_seconds(last.epoch) -
               Orbital.Foundation.Epoch.to_seconds(first.epoch) == 86400

      for index <- [0, 64, 128, 192, 256, 64, 0] do
        assert Orbital.Foundation.Epoch.to_seconds(TrajectoryBlocks.fetch(table, index).epoch) ==
                 Orbital.Foundation.Epoch.to_seconds(first.epoch) + index
      end

      assert TrajectoryBlocks.fetch(table, 86400) === last
    end)
  end

  test "sparse enumeration preserves scheduling, fallback rows and repeated-site windows" do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6)
    [first, second | rest] = mission["requests"]
    second = %{second | "target" => first["target"], "starts_at_s" => first["starts_at_s"] + 1}
    mission = %{mission | "requests" => [first, second | rest]}

    opts = [
      include_samples: false,
      refined_screen: true,
      discovery_workers: 2,
      service_unavailable_asset_ids: ["demo-6"]
    ]

    full = Reference.run!(mission, study, Keyword.put(opts, :batch_scan, false))
    parent = self()

    sink = fn batch ->
      send(parent, {:batch, batch})
      :ok
    end

    sparse = Reference.run!(mission, study, Keyword.put(opts, :discovery_sink, sink))

    for key <-
          ~w(requests activities opportunities selection_decisions attitude_planning remaining_resource_budgets),
        do: assert(sparse[key] == full[key])

    assert sparse["analyses"] == []
    rows = Map.new(full["analyses"], &{{&1["asset_id"], &1["request_id"]}, &1})

    batches =
      for asset <- mission["assets"] do
        id = asset["id"]
        assert_receive {:batch, %{"asset_id" => ^id} = batch}

        assert length(batch["analyses"]) + batch["indexed_exclusions"] ==
                 length(mission["requests"])

        for row <- batch["analyses"], do: assert(row == rows[{id, row["request_id"]}])
        batch
      end

    excluded = Enum.sum(Enum.map(batches, & &1["indexed_exclusions"]))
    assert excluded > 0
    assert sparse["sparse_discovery"]["indexed_exclusions"] == excluded
    assert sparse["sparse_discovery"]["evaluated_pairs"] + excluded == map_size(rows)
  end

  test "coarse summary pruning preserves windows when colocated customers have different requirements" do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6)
    [first, second | rest] = mission["requests"]

    second =
      second
      |> Map.put("target", %{first["target"] | "id" => second["target"]["id"]})
      |> put_in(["parameters", "site_service", "target", "value"], 1.0e5)

    mission = %{mission | "requests" => [first, second | rest]}

    opts = [
      include_samples: false,
      refined_screen: true,
      discovery_workers: 2,
      discovery_sink: :summary
    ]

    fine = Reference.run!(mission, study, opts)
    coarse = Reference.run!(mission, study, Keyword.put(opts, :coarse_scan_s, 16))

    for key <- ~w(opportunities activities selection_decisions attitude_planning),
        do: assert(fine[key] == coarse[key])

    assert coarse["sparse_discovery"]["indexed_exclusions"] >=
             fine["sparse_discovery"]["indexed_exclusions"]
  end

  test "verification partitions reconstruct the chosen horizon and resources, including search trials" do
    {m, base} = ConstellationScaling.fleet_inputs!("illumination", 6)

    for study <- [
          base,
          Map.put(base, "scheduling", %{"strategy" => "bounded_reassignment", "max_trials" => 2})
        ] do
      opts = [include_samples: false, refined_screen: true, discovery_sink: :summary]
      full = Reference.run!(m, study, opts)
      parent = self()

      sink = fn batch ->
        send(parent, {:verification, batch})
        :ok
      end

      streamed = Reference.run!(m, study, Keyword.put(opts, :verification_sink, sink))
      assert streamed["activities"] == full["activities"]
      assert streamed["selection_decisions"] == full["selection_decisions"]
      assert streamed["scheduling_search"] == full["scheduling_search"]

      for part <- ~w(horizon_coverage resource_feasibility),
          {id, row} <- full["attitude_planning"][part]["assets"] do
        assert_receive {:verification,
                        %{"section" => ^part, "asset_id" => ^id, "evidence" => ^row}}

        assert streamed["attitude_planning"][part]["assets"][id] ==
                 %{"status" => row["status"], "evidence_retention" => "summary"}
      end

      refute_receive {:verification, _}
    end
  end

  test "summary request batches preserve ordering, counts and sessions across workers" do
    alias Orbital.MissionAnalysis.SparseDiscovery
    assets = [%{id: "a"}, %{id: "b"}]
    requests = for i <- 1..5, do: %{id: "r#{i}"}
    select = fn asset -> if asset.id == "a", do: requests, else: [] end

    policy = %{
      state_at: nil,
      screening_state: nil,
      path_state: nil,
      discovery_shard: fn _, _, _, _ -> fn -> {nil, nil} end end
    }

    analyze = fn asset, batch, _ ->
      rows =
        for r <- batch,
            do: %{
              "asset_id" => asset.id,
              "request_id" => r.id,
              "status" => "opportunities_found",
              "opportunities" => [%{"id" => r.id}],
              "opportunity_evidence" => %{"windows" => [], "total_evaluation_count" => 3}
            }

      {:ok, rows, Map.new(batch, &{{asset.id, &1.id}, &1})}
    end

    run = fn sink ->
      SparseDiscovery.run(
        assets,
        requests,
        select,
        policy,
        nil,
        2,
        sink,
        analyze,
        &Function.identity/1
      )
    end

    expected = run.(:summary)

    assert {:ok, [], _, [_, _, _, _, _],
            {%{"indexed_exclusions" => 5, "opportunity_evaluation_count" => 15}, _}} = expected

    assert run.({:summary, fn _ -> 2 end}) === expected
  end

  test "skewed spacecraft can borrow unused grid budget without running a pair twice" do
    alias Orbital.MissionAnalysis.SparseDiscovery
    parent = self()
    assets = [%{id: "busy"}, %{id: "idle"}]
    requests = [%{id: "r"}]

    policy = %{
      state_at: nil,
      screening_state: nil,
      path_state: nil,
      discovery_shard: fn _, _, _, _ -> fn -> {nil, nil} end end
    }

    select = fn asset, _ -> if asset.id == "busy", do: requests, else: [] end
    charge = fn _, rows, _ -> 8 * length(rows) end

    analyze = fn asset, rows, _ ->
      for r <- rows, do: send(parent, {:confirmed, asset.id, r.id})
      {:ok, [], %{}}
    end

    run = fn budget, peak ->
      SparseDiscovery.run(
        assets,
        requests,
        {:admit, select, charge, budget, peak},
        policy,
        nil,
        2,
        {:summary, fn _ -> 1 end},
        analyze,
        &Function.identity/1
      )
    end

    assert {:ok, _, _, _, _} = run.(10, 10)
    assert_receive {:confirmed, "busy", "r"}
    refute_received {:confirmed, _, _}
    assert_raise ArgumentError, ~r/mission limit is 7/, fn -> run.(7, 10) end
    assert_raise ArgumentError, ~r/per-worker limit is 7/, fn -> run.(10, 7) end
    refute_received {:confirmed, _, _}
  end

  test "explicit sparse grid budgets admit bounded work and reject an undersized mission" do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6)
    opts = [refined_screen: true, discovery_sink: :summary, include_samples: false]
    baseline = Reference.run!(mission, study, opts)

    assert Reference.run!(mission, study, Keyword.put(opts, :sparse_grid_budget, 100_000_000)) ===
             baseline

    assert {:error, {:invalid_mission_analysis, reason}} =
             Reference.run_profiled(mission, study, Keyword.put(opts, :sparse_grid_budget, 1))

    assert reason =~ "mission limit is 1"

    assert Reference.run!(
             mission,
             study,
             Keyword.put(opts, :sparse_grid_budget, {:per_spacecraft, 100_000_000})
           ) === baseline

    assert {:error, {:invalid_mission_analysis, reason}} =
             Reference.run_profiled(
               mission,
               study,
               Keyword.put(opts, :sparse_grid_budget, {:per_spacecraft, 1})
             )

    assert reason =~ "spacecraft limit is 1"
  end

  test "a slow sink controls delivery and a rejected batch stops the run" do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6)
    parent = self()

    task =
      Task.async(fn ->
        sink = fn %{"asset_id" => id} ->
          send(parent, {:awaiting, id})

          receive do
            {:ack, reply} -> reply
          end
        end

        Reference.run_profiled(mission, study,
          include_samples: false,
          refined_screen: true,
          discovery_workers: 3,
          discovery_sink: sink
        )
      end)

    assert_receive {:awaiting, "demo-1"}, 10_000
    refute_receive {:awaiting, _}, 40
    send(task.pid, {:ack, :ok})
    assert_receive {:awaiting, "demo-2"}, 10_000
    send(task.pid, {:ack, {:error, :full}})
    assert Task.await(task) == {:error, {:discovery_sink_failed, "demo-2", :full}}
    refute_receive {:awaiting, _}
  end
end
