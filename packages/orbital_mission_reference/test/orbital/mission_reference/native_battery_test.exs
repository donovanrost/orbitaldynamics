defmodule Orbital.MissionReference.NativeBatteryTest do
  use ExUnit.Case, async: true

  if System.get_env("ORBITAL_TEST_PLATFORM_NIF") do
    alias Orbital.MissionAnalysis.Resource.{NativeBattery, NativeGrid}
    alias Orbital.Astro.{Scenario, SphericalScene}
    alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
    alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector, Vector3}

    alias Orbital.MissionAnalysis.Asset
    alias Orbital.MissionAnalysis.Budget
    alias Orbital.MissionAnalysis.Resource.{Battery, DataStorage, ReactionWheels, Thermal}
    alias Orbital.MissionAnalysis.Resource.Runner
    alias Orbital.MissionAnalysis.Support.ReplayCache
    alias Orbital.MissionAnalysis.Support.SampleMesh

    alias Orbital.MissionReference.{ReferenceResolution.RefinedScreen, TrajectoryBlocks}

    setup_all do
      unless Orbital.MissionAnalysis.Native.available?(),
        do: Orbital.MissionAnalysis.Native.load!(System.fetch_env!("ORBITAL_TEST_PLATFORM_NIF"))

      {:ok, dataset} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())

      scene =
        SphericalScene.new!(
          CentralBody.earth(),
          Frame.earth_inertial_j2000(),
          :utc,
          {CachedEnvironment, dataset}
        )

      %{scene: scene}
    end

    test "compact battery and recorder preserve independent replay when the grid is shared" do
      alias Orbital.MissionReference.{Attitude.Reference, TransceiverStudy, ImagingStudy}

      for module <- [TransceiverStudy, ImagingStudy] do
        {mission, study} = module.inputs!(1, 12)
        opts = module.options(mission)
        baseline = Reference.run!(mission, study, opts)

        {result, stages} =
          Budget.with_stage_times(fn ->
            Reference.run!(mission, study, Keyword.put(opts, :path_kernel, :native))
          end)

        assert Map.get(stages, "battery_native_hold", 0) > 0
        assert result === baseline
      end
    end

    test "mandatory edges, integer ties and adjacent floats follow the resource grid" do
      for a <- [0.0, 820_497_600.0], step <- [0.5, 1.0, 1.1, 7.0] do
        b = a + 30
        <<bits::64>> = <<a + step::float>>

        for i <- -2..2 do
          <<edge::float>> = <<bits + i::64>>
          bounds = [b + 5, edge, a - 1, a + 4, trunc(a) + 4, a, b]
          packed = for t <- bounds, into: <<>>, do: <<t::float-native>>
          expected = Enum.map(SampleMesh.epochs(a, b, step, bounds, :resource), &(&1 * 1.0))

          assert Orbital.MissionAnalysis.Native.KernelV11.diagnostic_epochs({a, b, step}, packed) ===
                   expected

          assert Orbital.MissionAnalysis.Native.KernelV11.stats({a, b, step}, packed) ===
                   {length(expected) - 1,
                    Enum.chunk_every(expected, 2, 1, :discard)
                    |> Enum.map(fn [x, y] -> y - x end)
                    |> Enum.max()}
        end
      end
    end

    test "platform distinguishes a declined span from a stopped prefix", %{scene: scene} do
      alias Orbital.MissionAnalysis.Native.KernelV11, as: Kernel
      {asset, refinement, a, b} = fixture(scene, true, 90)
      {:ok, session, _} = Battery.prepare(asset, scene, electrical_config("mppt", [[1, 1]]))
      sample = refinement.state_at

      policy = %{
        resources: %{compact_replay: true},
        horizon: %{start: Epoch.new!(a, :utc), stop: Epoch.new!(b, :utc)}
      }

      ctx =
        NativeBattery.prepare(
          asset,
          %{module: Battery, session: session, boundary_status: :complete},
          policy,
          sample,
          %{contact_source: {sample, refinement}}
        )

      solar = session.generation_session
      {:ok, {panels, _}} = NativeBattery.panel_pose(segment(a, b, 0, "hold"), solar, %{})
      span = {a, b, 30.0}
      initial = {35.0, 0.0, 0.0}

      run = fn range, edges, pose, model, loads ->
        Kernel.replay(ctx.source, range, edges, model, pose, loads, initial)
      end

      fixed = {{1.0, 0.0, 0.0}, {0.0, 1.0, 0.0}, {0.0, 0.0, 1.0}}
      tick = <<a::float-native>>

      for {grid, cells} <- [{tick, <<0>>}, {<<0>>, <<>>}, {:binary.copy(tick, 8193), <<>>}] do
        assert is_nil(Kernel.shadow_grid(ctx.source, grid, ctx.model.radii, fixed, [], cells))
      end

      pose = {panels, nil}
      idle = {0.0, 0.0}
      assert is_nil(run.(span, <<>>, {[], nil}, ctx.model, idle))
      assert is_nil(run.(span, <<>>, {List.duplicate(hd(panels), 33), nil}, ctx.model, idle))
      assert is_nil(run.({a - 1, b, 30.0}, <<>>, pose, ctx.model, idle))
      <<bits::64>> = <<a + 30::float>>
      edge = <<a + 30::float-native, bits + 1::native-64>>

      assert %{count: 1, stop: :epoch_resolution, low: {35.0, 1}} =
               run.(span, edge, pose, ctx.model, idle)

      zero = {0.0, 0.0, 0.0}
      limited = {panels, {a, 0.0, 30.0, {1.0, 0.0, 0.0, 0.0}, zero, zero}}
      assert %{count: 1, stop: :solar_input} = run.(span, <<>>, limited, ctx.model, idle)

      for {model, load} <- [
            {%{ctx.model | reserve: 34.9}, 12.0},
            {%{ctx.model | discharge_limit: 1.0}, 12.0},
            {%{ctx.model | reserve: 0.0}, 5000.0}
          ] do
        assert %{count: 0, stop: :battery_check, energy: {35.0, 1}} =
                 run.(span, <<>>, pose, model, {load, 0.0})
      end

      # In umbra the scene needs no fixed rotation. The next failed motion
      # lookup declines the entire shaded call, even after a successful row.
      electrical = fn shadow, pose, edges ->
        Kernel.electrical_replay(
          ctx.source,
          span,
          edges,
          {ctx.model, solar.electrical, shadow},
          pose,
          idle,
          initial
        )
      end

      empty = {nil, [], [], 0.0, false, []}
      assert {%{count: 1, stop: :solar_input}, [], 0} = electrical.(nil, limited, <<>>)
      assert is_nil(electrical.(empty, limited, <<>>))
      assert {%{count: 1, stop: :epoch_resolution}, [], 0} = electrical.(empty, limited, edge)
      assert {%{count: 0, stop: :solar_input}, [], 0} = electrical.(empty, {[], nil}, <<>>)
    end

    @tag :integration
    @tag timeout: 180_000
    test "platform reports survive reversed worker placement, loss and explicit retry" do
      alias Orbital.MissionReference.{ImagingStudy, NativeReplayFixture, TransceiverStudy}

      jobs = [
        {TransceiverStudy, nil},
        {TransceiverStudy, :thermal},
        {ImagingStudy, shaded(electrical_config("det_bus", [[1, 1]]))["generation"]}
      ]

      expected =
        for job <- jobs do
          scalar = NativeReplayFixture.power(job, false)
          assert NativeReplayFixture.power(job, true) === scalar
          scalar
        end

      first = platform_peer()
      second = platform_peer()

      run = fn peer, job ->
        :peer.call(peer, NativeReplayFixture, :power, [job, true], 60_000)
      end

      for placement <- [[first, second, first], [second, first, second]] do
        results =
          Enum.zip_with(placement, jobs, fn peer, job -> Task.async(fn -> run.(peer, job) end) end)

        assert Task.await_many(results, 65_000) === expected
      end

      :ok = :peer.stop(first)

      for {job, report} <- Enum.zip(jobs, expected) do
        assert catch_exit(run.(first, job))
        assert run.(second, job) === report
      end
    end

    defp platform_peer do
      {:ok, pid, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
      on_exit(fn -> if Process.alive?(pid), do: :peer.stop(pid) end)
      :ok = :peer.call(pid, :code, :add_paths, [:code.get_path()])
      {:ok, _} = :peer.call(pid, Application, :ensure_all_started, [:orbital_mission_reference])

      :ok =
        :peer.call(pid, Orbital.MissionAnalysis.Native, :load!, [
          System.fetch_env!("ORBITAL_TEST_PLATFORM_NIF")
        ])

      pid
    end

    test "integer widths retain the first maximum's type without disabling other segments" do
      segments = [%{start: 0, stop: 2}, %{start: 2.0, stop: 4.0}]

      assert {:ok, %{requested: 2, width: width}} =
               NativeGrid.build(segments, [0, 2, 4], 2.0, 2)

      assert width === 2

      assert {:ok, %{requested: 4, width: width}} =
               NativeGrid.build(segments, [0, 2, 4], 1.0, 4)

      assert width === 1.0
    end

    test "consecutive rounded ticks use the preceding mandatory edge" do
      a = 9.0e11
      b = a + 0.002

      for step <- [1.0e-6, 0.0001220703125] do
        expected = Enum.to_list(SampleMesh.epochs(a, b, step, [], :resource))

        assert Orbital.MissionAnalysis.Native.KernelV11.diagnostic_epochs({a, b, step}, <<>>) ===
                 expected
      end
    end

    test "integer cadence preserves integer ticks and an integer edge survives a prefix stop", %{
      scene: scene
    } do
      f = {_, _, a, b} = fixture(scene, false, 90)
      segments = [segment(trunc(a), b, 12, "hold")]

      {result, times} =
        Budget.with_stage_times(fn -> compare(f, scene, steps: [10, 2], segments: segments) end)

      assert times["battery_native_hold"] == 54
      {{%{"models" => [%{"levels" => levels}]}, _, _}, _} = result
      assert Enum.map(levels, & &1["maximum_requested_interval_s"]) === [10, 2]
      edge = trunc(a) + 2
      <<bits::64>> = <<edge::float>>
      <<after_edge::float>> = <<bits + 1::64>>

      {result, times} =
        Budget.with_stage_times(fn -> compare(f, scene, edges: [edge, after_edge]) end)

      assert times["battery_stop_epoch_resolution"] == 1

      assert {{%{
                 "models" => [
                   %{"levels" => [%{"evaluated_through_s" => ^edge, "status" => "unknown"}]}
                 ]
               }, 3, _}, _} = result
    end

    test "articulated and mixed panels commit only supported prefixes", %{scene: scene} do
      f = {_, _, a, b} = fixture(scene, false, 1800)

      joint = fn axis, limit ->
        %{
          "axis_body" => axis,
          "min_deg" => -limit,
          "max_deg" => limit,
          "initial_deg" => -0.0,
          "park_deg" => 0,
          "max_rate_deg_s" => 1,
          "max_accel_deg_s2" => 0.2
        }
      end

      for js <- [[joint.([0, 1, 0], 170)], [joint.([0, 0, 1], 80), joint.([0, 1, 0], 35)]],
          speed <- [0, 0.7] do
        c =
          update_in(config(), ["generation", "panels"], fn [p | ps] ->
            [Map.put(p, "drive", %{"joints" => js}) | ps]
          end)

        segments = [
          segment(a, b, 12, "hold", %{"angular_velocity_inertial_deg_s" => [0, speed, 0]})
        ]

        {_, times} =
          Budget.with_stage_times(fn ->
            compare(f, scene,
              config: c,
              segments: segments,
              steps: [3.0, 10.0],
              edges: [a + 33.125]
            )
          end)

        assert times["battery_native_hold"] > 500
        compare(f, scene, config: c, load: 200, fold: :checkpoint)

        for command <- [
              %{"kind" => "hold"},
              %{"kind" => "fixed", "angles_deg" => List.duplicate(15, length(js))},
              %{"kind" => "track", "offset_deg" => List.duplicate(180, length(js))}
            ] do
          partial = segment(a, a + 2, 12, "hold")

          commanded =
            segment(a + 2, b, 12, "hold")
            |> put_in([:mode, "parameters", "array_commands"], %{"panel-0" => command})

          compare(f, scene, config: c, segments: [partial, commanded], steps: [10.0])
        end

        {{_, _, prefix}, _} = compare(f, scene, config: c, fold: :append)

        changed =
          put_in(
            c,
            [
              "generation",
              "panels",
              Access.at(0),
              "drive",
              "joints",
              Access.at(0),
              "max_rate_deg_s"
            ],
            2
          )

        assert compare(f, scene, config: changed, fold: :append, prefix: prefix) ==
                 compare(f, scene, config: changed, fold: :append)
      end
    end

    defp tracked(axes, rate \\ 1) do
      joints =
        for axis <- axes do
          %{
            "axis_body" => axis,
            "min_deg" => -170,
            "max_deg" => 170,
            "initial_deg" => 0,
            "park_deg" => -20,
            "max_rate_deg_s" => rate,
            "max_accel_deg_s2" => 0.2
          }
        end

      update_in(config(), ["generation", "panels"], fn [p | ps] ->
        [Map.put(p, "drive", %{"joints" => joints}) | ps]
      end)
    end

    test "final sweep publishes a bounded idle verdict without inventing a final state", %{
      scene: scene
    } do
      {asset, refinement, a, b} = fixture(scene, false, 7200)
      id = asset.id
      q = Orbital.Foundation.Quaternion.new!({0.34, -0.52, 0.72, 0.21})
      initial = %{epoch: Epoch.new!(a, :utc), quaternion: q, angular_velocity_deg_s: {0, 0, 0}}
      limits = %{initial: initial, max_rate_deg_s: 1, max_accel_deg_s2: 1, settling_s: 0}
      terminal = %{frame: scene.frame, quaternion: q, mode: "idle"}
      modes = %{"idle" => %{"power_load_w" => 12}}

      resources = %{
        compact_replay: true,
        max_evaluations: 100_000,
        sample_steps_s: [10.0, 2.0],
        max_intervals_per_asset: 10_000
      }

      policy = %{
        assets: %{id => limits},
        resources: resources,
        horizon: %{start: initial.epoch, stop: Epoch.new!(b, :utc), terminals: %{id => terminal}},
        path_constraints: %{assets: %{id => %{modes: modes}}}
      }

      model = prepared("store", Battery, tracked([[0, 1, 0]]), asset, scene)
      model = Map.put(model, :boundaries, Battery.boundaries(model.session))

      cache = %{
        idle_battery_source: {refinement.state_at, refinement},
        audit_terminal_bounds: true,
        resource: %{policy: resources, prepared: %{id => [model]}, evaluations: 0}
      }

      assert {:ok, report, _} =
               Runner.finish(%{id => asset}, [], policy, refinement.state_at, cache)

      assert report["status"] == "supported"
      [row] = Orbital.MissionAnalysis.ReportData.encode(report["assets"][id]["models"])
      assert row["resolution_status"] == "certified_by_terminal_bound"

      for level <- row["levels"] do
        assert level["final_state"] == :null
        assert level["reserve_certificate"]["ends_at_s"] == b
      end
    end

    test "terminal bounds start at an exact grid point and never publish a predicted state", %{
      scene: scene
    } do
      f = {_, _, a, b} = fixture(scene, false, 7200)
      hold = %{segment(a, b, 12, "hold") | scope: "terminal"}

      opts = [
        config: tracked([[0, 1, 0]]),
        segments: [hold],
        steps: [10.0, 2.0, 1.0],
        edges: [a + 50.125, a + 3000.5]
      ]

      {{%{"models" => [exact]}, count, _}, _} = replay(f, scene, true, opts)

      {{{%{"models" => [row]}, used, _}, _}, times} =
        Budget.with_stage_times(fn ->
          replay(f, scene, true, [tail: :idle] ++ opts)
        end)

      assert times["array_tail_certificates"] == 3, inspect(times)
      assert row["resolution_status"] == "certified_by_terminal_bound"
      assert count - used == times["array_tail_avoided"]

      for {level, actual} <- Enum.zip(row["levels"], exact["levels"]) do
        proof = level["reserve_certificate"]
        assert level["final_state"] == :null
        assert proof["enclosed_at_s"] == level["evaluated_through_s"]
        assert proof["lower_energy_wh"] <= actual["state_extrema"]["energy_wh"]["min"]
        assert proof["end_lower_energy_wh"] <= actual["final_state"].value["energy_wh"]
      end
    end

    test "bounded proposals preserve exact prefixes across pointing laws, commands and eclipse",
         %{scene: scene} do
      alias Orbital.Attitude.{Law, Profile}
      :rand.seed(:exsss, {120, 782, 91})
      f = {_, _, a, b} = fixture(scene, false, 7200)
      z = {:inertial, {0, 0, 1}}
      source = %{scene: scene, prepared_site: {:site, {5000, 3000, 2200}, nil}}

      laws = [
        Law.inertial({1, 0, 0, 0}),
        Law.nadir(),
        Law.sun_track(z),
        Law.target_track(:site, z)
      ]

      for law <- laws,
          axes <- [[[0, 1, 0]], [[0, 0, 1], [0, 1, 0]]],
          kind <- ["track", "park", "fixed", "hold", "offset"] do
        split = a + 10 + :rand.uniform() * 90
        act = segment(a, split, 14, "activity")

        activity =
          Map.merge(act, %{
            profile: Profile.law(a, split, law, :orbit, 0.1),
            binding: {%{id: "target"}, source, %{}, %{max_evaluations: 1000}},
            replay_identity: {:activity, "target", law}
          })

        angles = for _ <- axes, do: :rand.uniform() * 150 - 75

        command =
          case kind do
            "offset" -> %{"kind" => "track", "offset_deg" => angles}
            "fixed" -> %{"kind" => kind, "angles_deg" => angles}
            _ -> %{"kind" => kind}
          end

        hold = %{segment(split, b, 8 + :rand.uniform() * 5, "hold") | scope: "terminal"}
        hold = put_in(hold, [:mode, "parameters", "array_commands"], %{"panel-0" => command})
        cfg = tracked(axes, 0.5 + 2 * :rand.uniform())
        # Restrict elevation so only the principal branch fits.
        cfg =
          if length(axes) == 2 do
            update_in(
              cfg,
              ["generation", "panels", Access.at(0), "drive", "joints", Access.at(1)],
              &Map.merge(&1, %{"min_deg" => -80, "max_deg" => 80})
            )
          else
            cfg
          end

        opts = [
          config: cfg,
          segments: [activity, hold],
          steps: [9.0, 3.0],
          fold: :append,
          edges: [split + 1.125, a + 1600.125, b - 0.25]
        ]

        {{%{"models" => [exact]}, _, prefix}, _} = replay(f, scene, true, opts)

        {{{%{"models" => [row]}, _, saved}, _}, stages} =
          Budget.with_stage_times(fn ->
            replay(f, scene, true, [tail: :route] ++ opts)
          end)

        assert saved === prefix
        assert row["status"] == exact["status"]
        assert row["status"] == "supported"

        assert stages["array_tail_audited"] == 2, inspect({kind, axes, stages})

        for {level, actual} <- Enum.zip(row["levels"], exact["levels"]) do
          if proof = level["reserve_certificate"] do
            assert proof["lower_energy_wh"] <= actual["state_extrema"]["energy_wh"]["min"]
            assert proof["end_lower_energy_wh"] <= actual["final_state"].value["energy_wh"]
          else
            assert level === actual
          end
        end
      end
    end

    test "failed bounds continue on the original ticks and retain exact violation evidence", %{
      scene: scene
    } do
      f = {_, _, a, b} = fixture(scene, false, 1800)
      hold = %{segment(a, b, 140, "hold") | scope: "terminal"}

      opts = [
        config: tracked([[0, 1, 0]]),
        segments: [hold],
        steps: [3.1, 7.25],
        edges: [a + 17.125, a + 36.2, a + 85.6]
      ]

      exact = replay(f, scene, true, opts)

      {result, stages} =
        Budget.with_stage_times(fn -> replay(f, scene, true, [tail: :idle] ++ opts) end)

      assert stages["array_tail_declined_reserve"] == 2
      assert result === exact
      assert {{%{"status" => "violated"}, _, _}, _} = result

      for cfg <- [
            tracked([[0, 1, 0]], 0.0001),
            Map.put(tracked([[0, 1, 0]]), "max_discharge_bus_w", 5)
          ] do
        opts = Keyword.put(opts, :config, cfg)
        assert replay(f, scene, true, [tail: :idle] ++ opts) === replay(f, scene, true, opts)
      end
    end

    test "point-Sun replay, unresolved edges and an unreached enclosure retain exact behavior", %{
      scene: scene
    } do
      f = {_, _, a, b} = fixture(scene, false, 1800)
      hold = %{segment(a, b, 12, "hold") | scope: "terminal"}
      drive = tracked([[0, 1, 0]])

      point =
        update_in(drive, ["generation"], fn g ->
          g
          |> Map.drop(~w(solar_radius_km event_search))
          |> Map.put("shadow_model", "cylindrical_point_sun")
        end)

      <<bits::64>> = <<a + 500.0::float>>
      <<adjacent::float>> = <<bits + 1::64>>

      for {cfg, edges, reason} <- [
            {point, [], nil},
            {tracked([[0, 1, 0]], 0.0001), [], "transient"},
            {drive, [a + 500.0, adjacent], "unresolved"},
            {Map.put(drive, "max_discharge_bus_w", 11), [], "discharge"}
          ] do
        opts = [config: cfg, segments: [hold], steps: [7.0], edges: edges]

        {actual, stages} =
          Budget.with_stage_times(fn ->
            replay(f, scene, true, [tail: :idle] ++ opts)
          end)

        assert actual === replay(f, scene, true, opts)
        if reason, do: assert(stages["array_tail_declined_" <> reason] == 1, inspect(stages))
        refute stages["array_tail_certificates"]
      end
    end

    defp fixture(scene, checkpoint, duration) do
      a = scene.environment_config.coverage["starts_at_s"] * 1.0
      epoch = Epoch.new!(a, :utc)
      {:ok, env} = CachedEnvironment.at(epoch, scene.environment_config)
      sun = List.to_tuple(env.sun_direction)
      axis = Vector3.cross(sun, {0, 0, 1})
      v = Vector3.scale(axis, :math.sqrt(scene.body.mu_km3_s2 / 7000) / Vector3.norm(axis))
      initial = StateVector.new!(Vector3.scale(sun, -7000), v, epoch, scene.frame)

      scenario =
        Scenario.new!("battery", Spacecraft.new!("probe", 1), initial,
          duration_s: duration,
          output_step_s: 30
        )

      TrajectoryBlocks.with_store(fn dir ->
        {traj, table} =
          if checkpoint == :cubic do
            ctx = %{
              scenario: scenario,
              epoch: scenario.initial_state.epoch,
              duration: scenario.duration_s,
              step: 30
            }

            data =
              Orbital.Astro.Trajectory.Provider.prepare!(
                %{"kind" => "numerical", "gravity" => "j2"},
                ctx
              )

            TrajectoryBlocks.store!(dir, scenario.id, data, nil)
          else
            TrajectoryBlocks.propagate!(dir, scenario, 30, checkpoint, nil, nil)
          end

        asset = Asset.new!("probe", traj, %{}, %{})

        {sample, _, lookup, _} =
          RefinedScreen.projectable!(
            [asset],
            30,
            scene,
            true,
            [],
            %{asset.id => TrajectoryBlocks.portable(table)},
            nil,
            :deferred
          )

        refinement = %{screening: RefinedScreen, state_at: sample, path_state: lookup}
        {asset, refinement, a, a + duration}
      end)
    end

    defp circuit(base) do
      Map.merge(Map.take(base, ~w(phase_load_w generation)), %{
        "storage" => "equivalent_circuit",
        "series" => 4,
        "parallel" => 2,
        "temperature_k" => 298,
        "initial_soc" => 0.95,
        "max_depth_of_discharge" => 0.9,
        "charge_converter_efficiency" => 0.95,
        "discharge_converter_efficiency" => 0.9,
        "cell" => %{
          "soc" => [0, 0.5, 1],
          "ocv_v" => [3, 3.65, 4.2],
          "entropy_v_k" => [-0.0001, 0, 0.0001],
          "capacity_ah" => 3,
          "temperature_k" => [250, 320],
          "reference_k" => 298,
          "min_v" => 3,
          "max_v" => 4.2,
          "charge_ohm" => [[0.3, 0.2, 0.3], [0.1, 0.05, 0.1]],
          "discharge_ohm" => [[0.3, 0.3, 0.3], [0.1, 0.08, 0.1]],
          "charge_window_k" => [273, 320],
          "discharge_window_k" => [250, 320],
          "charge_a" => 2,
          "discharge_a" => 5,
          "rc" => %{"capacitance_f" => 600, "resistance_ohm" => [0.1, 0.05]}
        }
      })
    end

    test "circuit prefixes preserve charge taper, discharge, stops and domain misses", %{
      scene: scene
    } do
      f = fixture(scene, false, 240)

      for load <- [0, 515, 1000], temp <- [240, 263, 298] do
        {_, times} =
          Budget.with_stage_times(fn ->
            compare(f, scene,
              config: Map.put(circuit(config()), "temperature_k", temp),
              load: load,
              steps: [1.0, 15.0]
            )
          end)

        if temp == 298 and load == 0, do: assert(Map.get(times, "battery_native_hold", 0) > 0)
      end
    end

    defp electrical_config(kind, masks, opts \\ []) do
      record =
        Application.app_dir(:orbital_components, "priv/examples/solar_cell.json")
        |> File.read!()
        |> :json.decode()

      strings =
        for mask <- masks do
          base = %{
            "channel" => "main",
            "count" => 4,
            "cells_per_group" => 8,
            "mask" => mask,
            "harness_ohm" => 0.08,
            "blocking_v" => 0.35,
            "bypass_v" => 0.5
          }

          if opts[:node],
            do: Map.put(base, "temperature_node", opts[:node]),
            else: Map.put(base, "temperature_k", 301)
        end

      limits =
        if kind == "mppt",
          do: %{"min_v" => 5, "max_v" => 45, "tracking_efficiency" => 0.99},
          else: %{"bus_v" => 28}

      ch =
        Map.merge(limits, %{
          "id" => "main",
          "kind" => kind,
          "conversion_efficiency" => 0.91,
          "max_input_w" => 122
        })

      update_in(config(), ["generation"], fn g ->
        panels =
          for p <- Enum.take(g["panels"], if(length(masks) == 1, do: 1, else: 2)) do
            panel = p |> Map.delete("efficiency") |> Map.put("strings", strings)
            if opts[:drive], do: Map.put(panel, "drive", opts[:drive]), else: panel
          end

        Orbital.MissionReference.Design.SolarCell.configuration!(
          record,
          %{"panels" => panels, "channels" => [ch]},
          Map.drop(g, ~w(kind panels max_array_input_w bus_efficiency))
        )
      end)
    end

    defp direct(c) do
      circuit(c)
      |> Map.drop(~w(charge_converter_efficiency discharge_converter_efficiency))
      |> put_in(["generation", "electrical", "channels"], [
        %{"id" => "main", "kind" => "battery_bus"}
      ])
    end

    test "battery bus batches preserve polarization, shunt and shed latch through grid joins", %{
      scene: scene
    } do
      f = {_, _, a, b} = fixture(scene, true, 240)

      for masks <- [[[1, 1]], [[1, 0.2], [0, 0.8]]], load <- [0, 12, 400] do
        c =
          direct(electrical_config("det_bus", masks)) |> Map.put("shed_order", ["payload", "aux"])

        seg = segment(a, b, load, "hold")

        seg =
          if load == 400,
            do:
              put_in(seg, [:mode, "parameters", "sheddable_w"], %{"payload" => 350, "aux" => 30}),
            else: seg

        {result, stages} =
          Budget.with_stage_times(fn ->
            compare(f, scene, config: c, segments: [seg], steps: [10.0], edges: [a + 21.75])
          end)

        assert stages["battery_native_hold"] == 25
        {{%{"models" => [%{"levels" => [level]}]}, _, _}, _} = result
        assert level["final_state"].value["bus"]["min_v"] > 0

        if load == 400 do
          assert level["status"] == "violated"

          assert_in_delta level["final_state"].value["shed_by_group_wh"]["payload"],
                          350 * 240 / 3600,
                          1.0e-12
        end
      end
    end

    test "cold full cells can shunt sunlight above the charge ceiling without forced discharge",
         %{scene: scene} do
      f = {_, _, a, b} = fixture(scene, true, 2400)

      c =
        direct(electrical_config("det_bus", [[1, 1], [1, 0.2]]))
        |> Map.merge(%{"initial_soc" => 1.0, "temperature_k" => 263})
        |> put_in(["cell", "entropy_v_k"], [-0.0001, 0, -0.0001])

      {result, stages} =
        Budget.with_stage_times(fn ->
          compare(f, scene, config: c, segments: [segment(a, b, 0, "hold")], steps: [20.0])
        end)

      assert stages["battery_native_hold"] == 120
      {{%{"models" => [%{"levels" => [level]}]}, _, _}, _} = result
      state = level["final_state"].value
      assert level["status"] == "supported"
      assert state["soc"] == 1 and state["throughput_ah"] == 0
      assert state["curtailed_wh"] > 0
      assert_in_delta state["bus"]["min_v"], 4 * 4.2035, 1.0e-12
    end

    test "reserve crossing hands a latched segment back to scalar and the next segment resets", %{
      scene: scene
    } do
      f = {_, _, a, b} = fixture(scene, true, 240)

      c =
        direct(electrical_config("det_bus", [[1, 1]]))
        |> Map.merge(%{"shed_order" => ["payload"], "max_depth_of_discharge" => 0.06})

      first =
        put_in(segment(a, b - 10, 400, "hold"), [:mode, "parameters", "sheddable_w"], %{
          "payload" => 350
        })

      segments = [first, segment(b - 10, b, 5, "activity")]

      {result, stages} =
        Budget.with_stage_times(fn ->
          compare(f, scene, config: c, segments: segments, steps: [10.0])
        end)

      assert stages["battery_native_hold"] in 1..22
      assert stages["battery_stop_battery_check"] >= 1
      {{%{"models" => [%{"levels" => [level]}]}, _, _}, _} = result
      state = level["final_state"].value
      assert state["bus"]["latched"] == 0
      assert_in_delta state["shed_wh"], 350 * 230 / 3600, 1.0e-12
    end

    defp shaded(c) do
      update_in(c, ["generation"], fn g ->
        [p] = g["panels"]
        [s] = p["strings"]

        string =
          Map.merge(s, %{
            "groups_m" => [[-0.5, -0.5, 0, -0.25], [0, -0.5, 0.5, -0.25]],
            "cell_grid" => [4, 2],
            "copy_pitch_m" => [0, 0.25]
          })

        panel =
          Map.merge(p, %{
            "strings" => [string],
            "in_plane_body" => [0, 1, 0],
            "origin_body_m" => [0, 0, 0],
            "outline_m" => [-0.5, -0.5, 0.5, 0.5]
          })

        box = %{
          "id" => "bus",
          "frame" => "body",
          "shape" => "box",
          "center_m" => [0.4, 0.12, 0.2],
          "axes" => [[0, 1, 0], [0, 0, 1]],
          "size_m" => [0.28, 0.32, 0.15]
        }

        Map.merge(g, %{
          "panels" => [panel],
          "structure" => [box],
          "group_illumination" => "minimum_cell"
        })
      end)
    end

    defp boom do
      %{
        "id" => "boom",
        "shape" => "cylinder",
        "frame" => "body",
        "axis" => [1, 0, 0],
        "base_m" => [0.1, 0.25, 0],
        "length_m" => 0.25,
        "radius_m" => 0.5
      }
    end

    defp sunlit(scene) do
      {asset, refinement, a, b} = fixture(scene, true, 2100)
      {:ok, env} = CachedEnvironment.at(Epoch.new!(a, :utc), scene.environment_config)
      {x, y, z} = List.to_tuple(env.sun_direction)
      seg = segment(a + 1500, b, 12, "hold", %{"quaternion_wxyz" => [1 + x, 0, -z, y]})
      {{asset, refinement, a + 1500, b}, [seg]}
    end

    defp coarse_boom, do: Map.put(boom(), "max_radial_excess_m", 0.001)

    test "a cylindrical boom reproduces scalar clipping in native replay", %{scene: scene} do
      {f, segments} = sunlit(scene)

      for shape <- [boom(), coarse_boom()] do
        cfg =
          put_in(shaded(electrical_config("det_bus", [[1, 1]])), ["generation", "structure"], [
            shape
          ])

        {_, stages} =
          Budget.with_stage_times(fn ->
            compare(f, scene, config: cfg, segments: segments, steps: [20.0])
          end)

        assert is_number(stages["shadow_partial_intervals"]) and
                 stages["shadow_partial_intervals"] > 0
      end
    end

    if System.get_env("SOLAR_SHADOW_TIMING") do
      test "native silhouette timing", %{scene: scene} do
        {f, segments} = sunlit(scene)
        c = shaded(electrical_config("det_bus", [[1, 1]]))

        box = %{
          hd(c["generation"]["structure"])
          | "center_m" => [0.225, 0.25, 0],
            "size_m" => [1, 1, 0.25]
        }

        for shape <- [box, boom(), coarse_boom()] do
          cfg = put_in(c, ["generation", "structure"], [shape])

          times =
            for _ <- 1..3 do
              {_, stages} =
                Budget.with_stage_times(fn ->
                  replay(f, scene, true, config: cfg, segments: segments, steps: [0.25])
                end)

              assert stages["shadow_partial_intervals"] == 2400, inspect(stages)
              stages["battery_kernel"] * 1.0e6 / stages["shadow_native_intervals"]
            end

          IO.inspect(times,
            label: "#{shape["shape"]} #{shape["max_radial_excess_m"]} ns/interval"
          )
        end
      end
    end

    test "structural geometry declines energy handoff, idle and route shortcuts", %{scene: scene} do
      alias Orbital.MissionReference.ReferenceResolution.IdleBattery
      {asset, refinement, a, b} = fixture(scene, true, 240)
      c = shaded(electrical_config("det_bus", [[1, 1]]))

      assert_raise ArgumentError, fn ->
        Orbital.MissionReference.Design.Replay.require_energy_state!(%{"configuration" => c})
      end

      model = prepared("store", Battery, c, asset, scene)

      policy = %{
        horizon: %{start: Epoch.new!(a, :utc), stop: Epoch.new!(b, :utc)},
        resources: %{max_intervals_per_asset: 10000, sample_steps_s: [10]},
        assets: %{asset.id => %{}}
      }

      cache = %{
        resource: %{prepared: %{asset.id => [model]}},
        idle_battery_source: {refinement.state_at, refinement}
      }

      assert IdleBattery.prepare_route(asset, policy, refinement, cache) == nil
      assert IdleBattery.route(model.session, [], %{}, policy) == nil

      assert IdleBattery.certify(
               model,
               asset,
               [segment(a, b, 12, "hold")],
               [{10, {:ok, [{nil, a, b}]}}],
               policy,
               refinement.state_at,
               cache
             ) == nil
    end

    test "fixed holds preserve eclipse brackets, logical charges and exhaustion", %{scene: scene} do
      for reconstruction <- [true, :cubic] do
        f = {_, _, a, b} = fixture(scene, reconstruction, 6000)
        {:ok, env} = CachedEnvironment.at(Epoch.new!(a, :utc), scene.environment_config)
        {x, y, z} = List.to_tuple(env.sun_direction)
        c = electrical_config("det_bus", [[1, 1]]) |> shaded()

        for {sign, expected} <- [{1, :shadow}, {-1, :clear}] do
          seg =
            segment(a, b, 5, "hold", %{
              "quaternion_wxyz" => [1 + sign * x, 0, -sign * z, sign * y]
            })

          opts = [segments: [seg], config: c, steps: [30.0]]
          {_, times} = Budget.with_stage_times(fn -> compare(f, scene, opts) end)
          assert times["shadow_grid_samples"] == 299

          if expected == :shadow do
            assert times["shadow_edges"] == 4
          else
            assert times["shadow_grid_clear"] == 299
          end

          for cap <- [[max: 100], [admission: 100], [admission: 301]] do
            {_, fallback} = Budget.with_stage_times(fn -> compare(f, scene, cap ++ opts) end)
            if cap != [admission: 301], do: refute(Map.has_key?(fallback, "shadow_grid_samples"))
          end
        end
      end
    end

    test "structural contacts split native fixed array replay without changing scalar prefixes",
         %{scene: scene} do
      f = {_, _, a, b} = fixture(scene, true, 2100)

      segments = [
        segment(a, a + 100, 12, "hold"),
        segment(a + 100, b, 12, "slew_accelerate", %{
          "angular_velocity_inertial_deg_s" => [0, 0.45, 0]
        })
      ]

      for kind <- ~w(det_bus mppt) do
        c =
          electrical_config(kind, [[1, 1]])
          |> shaded()
          |> put_in(["phase_load_w", "slew_accelerate"], 5)

        for cfg <- [c, circuit(c), direct(c)] do
          {result, stages} =
            Budget.with_stage_times(fn ->
              compare(f, scene, config: cfg, segments: segments, steps: [20.0], fold: :append)
            end)

          assert stages["shadow_native_intervals"] > 0 and
                   is_number(stages["shadow_native_intervals"]),
                 inspect(result)

          assert stages["shadow_edges"] > 0 and is_number(stages["shadow_edges"])

          assert is_number(stages["shadow_partial_intervals"]) and
                   stages["shadow_partial_intervals"] > 0
        end
      end
    end

    test "a shaded native prefix hands shadow duration back to scalar at reserve", %{scene: scene} do
      {f, [seg]} = sunlit(scene)
      c = electrical_config("det_bus", [[1, 1]]) |> shaded() |> Map.put("reserve_wh", 34)

      {result, stages} =
        Budget.with_stage_times(fn ->
          compare(f, scene,
            config: c,
            segments: [put_in(seg.mode["parameters"]["power_load_w"], 180)],
            steps: [1.0]
          )
        end)

      assert {{%{"status" => "violated"}, _, _}, _} = result
      assert stages["shadow_native_intervals"] in 1..239
      assert stages["battery_prefix_stop"] == 1
    end

    test "electrical channels retain exact energy and circuit prefixes through movement and eclipse",
         %{scene: scene} do
      f = {_, _, a, b} = fixture(scene, true, 2400)

      segments = [
        segment(a, a + 1280, 12, "hold"),
        segment(a + 1280, a + 1300, 12, "activity"),
        segment(a + 1300, b, 12, "slew_accelerate", %{
          "angular_velocity_inertial_deg_s" => [0, 0.45, 0]
        })
      ]

      for kind <- ~w(det_bus mppt), masks <- [[[1, 1]], [[1, 0.2], [0, 0.8]], [[0.25, 1, 0.8]]] do
        c = put_in(electrical_config(kind, masks), ["phase_load_w", "slew_accelerate"], 5)

        for cfg <- [c, circuit(c), direct(c)] do
          {_, stages} =
            Budget.with_stage_times(fn ->
              compare(f, scene, config: cfg, segments: segments, steps: [20.0], fold: :append)
            end)

          assert Map.get(stages, "battery_native_hold", 0) > 0
          assert Map.get(stages, "battery_native_slew_accelerate", 0) > 0
        end
      end
    end

    test "a fixed-temperature route certificate encloses sampled booking energy", %{scene: scene} do
      alias Orbital.MissionReference.ReferenceResolution.IdleBattery
      f = {asset, refinement, a, b} = fixture(scene, true, 2400)

      policy = %{
        resources: %{sample_steps_s: [10], max_intervals_per_asset: 10000},
        horizon: %{start: Epoch.new!(a, :utc), stop: Epoch.new!(b, :utc)}
      }

      segments = [
        segment(a, a + 1300, 12, "hold"),
        Map.put(
          segment(a + 1300, a + 1350, 20, "activity"),
          :replay_identity,
          {:activity, "target", 1}
        ),
        segment(a + 1350, b, 12, "hold")
      ]

      for kind <- ~w(mppt det_bus) do
        c = electrical_config(kind, [[1, 1], [1, 0.2]])
        {:ok, session, _} = Battery.prepare(asset, scene, c)
        cache = %{resource: %{prepared: %{asset.id => [%{module: Battery, session: session}]}}}
        prepared = IdleBattery.prepare_route(asset, policy, refinement, cache)
        assert is_map(prepared)
        proof = IdleBattery.route(session, segments, prepared, policy)
        assert is_map(proof) and proof["credited_sunlight_s"] > 0
        assert Enum.any?(proof["phase_bounds"], &(&1["minimum_lit_generation_w"] > 0))

        assert {{%{"status" => "supported", "models" => [model]}, _, _}, _} =
                 replay(f, scene, false, config: c, segments: segments, steps: [10.0])

        assert proof["lower_energy_wh"] <=
                 hd(model["levels"])["state_extrema"]["energy_wh"]["min"]
      end
    end

    test "electrical articulation and thermal pairing deliberately use scalar replay", %{
      scene: scene
    } do
      alias Orbital.MissionAnalysis.Resource.ThermalNetwork
      f = {asset, _, a, b} = fixture(scene, false, 1800)

      drive = %{
        "joints" => [
          %{
            "axis_body" => [0, 1, 0],
            "min_deg" => -170,
            "max_deg" => 170,
            "max_rate_deg_s" => 1,
            "max_accel_deg_s2" => 0.2,
            "park_deg" => 0,
            "initial_deg" => 0
          }
        ]
      }

      c = electrical_config("det_bus", [[1, 1]], drive: drive)

      {_, stages} =
        Budget.with_stage_times(fn ->
          compare(f, scene,
            config: c,
            steps: [30.0],
            segments: [segment(a, b, 12, "hold")],
            tail: :route
          )
        end)

      assert Map.get(stages, "electrical_drive_native_declined", 0) > 0
      assert Map.get(stages, "electrical_terminal_bound_declined", 0) > 0
      assert Map.get(stages, "electrical_bound_declined", 0) > 0
      assert Map.get(stages, "battery_native_hold", 0) == 0
      compare(f, scene, config: direct(c), steps: [30.0], segments: [segment(a, b, 12, "hold")])
      linked = electrical_config("mppt", [[1, 1]], node: "wing")

      network = %{
        "nodes" => [
          %{
            "id" => "wing",
            "initial_temperature_k" => 290,
            "heat_capacity_j_k" => 100,
            "survival" => [180, 440],
            "operating" => [200, 410]
          }
        ],
        "couplings" => [],
        "surfaces" => [],
        "heaters" => [],
        "battery_resource_id" => "store",
        "absolute_tolerance_k" => 0.00001,
        "max_substeps_per_interval" => 256,
        "phase_heat_w" => %{"hold" => %{}}
      }

      net = prepared("net", ThermalNetwork, network, asset, scene)
      battery = prepared("store", Battery, linked, asset, scene)
      assert_raise ArgumentError, fn -> ThermalNetwork.validate_pairs!([battery]) end
      ThermalNetwork.validate_pairs!([battery, net])

      seg =
        update_in(
          segment(a, b, 12, "hold"),
          [:mode, "parameters"],
          &Map.merge(&1, %{
            "network_heat_w" => %{"wing" => 1},
            "network_rejection_w_k" => %{},
            "network_operating" => ["wing"]
          })
        )

      {result, stages} =
        Budget.with_stage_times(fn ->
          compare(f, scene,
            config: linked,
            models: fn m -> [m, net] end,
            steps: [30.0],
            segments: [seg]
          )
        end)

      assert {{%{"status" => "supported"}, _, _}, _} = result

      assert {{%{"status" => "supported"}, _, _}, _} =
               compare(f, scene,
                 config: direct(linked),
                 models: fn m -> [m, net] end,
                 steps: [30.0],
                 segments: [seg]
               )

      assert Map.get(stages, "electrical_thermal_native_declined", 0) > 0
      assert Map.get(stages, "thermal_native", 0) == 0
    end

    defp config do
      %{
        "initial_wh" => 35,
        "capacity_wh" => 50,
        "reserve_wh" => 8,
        "charge_efficiency" => 0.9,
        "discharge_efficiency" => 0.8,
        "phase_load_w" => %{"hold" => 0, "activity" => 0},
        "generation" => %{
          "kind" => "solar_array",
          "irradiance" => %{
            "kind" => "inverse_square",
            "reference_distance_km" => 149_597_870,
            "reference_irradiance_w_m2" => 1361
          },
          "solar_radius_km" => 695_700,
          "shadow_model" => "finite_sun",
          "bus_efficiency" => 0.91,
          "max_array_input_w" => 550,
          "event_search" => %{
            "max_check_step_s" => 20,
            "time_tolerance_s" => 0.01,
            "max_iterations" => 64,
            "max_evaluations" => 100_000
          },
          "panels" =>
            for(
              {n, i} <-
                Enum.with_index([
                  [1, 0, 0],
                  [-1, 0, 0],
                  [0, 1, 0],
                  [0, -1, 0],
                  [0, 0, 1],
                  [0, 0, -1]
                ]),
              do: %{"id" => "panel-#{i}", "normal_body" => n, "efficiency" => 0.3, "area_m2" => 2}
            )
        }
      }
    end

    defp segment(a, b, load, kind, attrs \\ %{}) do
      p = %{
        "kind" => kind,
        "starts_after_s" => 0.0,
        "ends_after_s" => b - a,
        "angular_velocity_inertial_deg_s" => [0, 0, 0],
        "angular_acceleration_inertial_deg_s2" => [0, 0, 0],
        "quaternion_wxyz" => [0.34, -0.52, 0.72, 0.21]
      }

      p = Map.merge(p, attrs)
      origin = a - p["starts_after_s"]
      plan = %{"source_epoch_s" => origin, "phases" => [p]}

      %{
        start: a,
        stop: b,
        phase: kind,
        scope: kind,
        mode: %{"parameters" => %{"power_load_w" => load}},
        replay_identity:
          if(kind == "activity", do: {:activity, "target"}, else: {:motion, origin, p, [p]}),
        profile: Orbital.Attitude.Profile.motion(plan)
      }
    end

    defp replay({asset, refinement, a, b}, scene, native, opts) do
      sample = refinement.state_at
      {:ok, session, _} = Battery.prepare(asset, scene, opts[:config] || config())

      model = %{
        id: "store",
        module: Battery,
        session: session,
        initial: Battery.initial(session),
        assumptions: %{},
        boundary_status: :complete
      }

      models = if opts[:models], do: opts[:models].(model), else: [model]

      resources = %{
        compact_replay: true,
        max_evaluations: opts[:max] || 100_000,
        sample_steps_s: opts[:steps] || [1.0],
        max_intervals_per_asset: opts[:limit] || 10000
      }

      policy = %{
        resources: resources,
        horizon: %{start: Epoch.new!(a, :utc), stop: Epoch.new!(b, :utc)}
      }

      segments =
        opts[:segments] ||
          [
            segment(a, b - 10, opts[:load] || 12, "hold"),
            segment(b - 10, b - 5, 0, "activity"),
            segment(b - 5, b, 0, "hold")
          ]

      boundaries = opts[:edges] || []

      cache = %{
        values: %{},
        evaluations: 0,
        resource: %{policy: resources, evaluations: 0},
        resource_state_at: sample,
        resource_mesh: nil,
        resource_prefix: opts[:prefix] || %{}
      }

      cache = if native, do: Map.put(cache, :contact_source, {sample, refinement}), else: cache

      cache =
        case opts[:fold] do
          :append -> Map.put(cache, :resource_mesh, {:append, segments, boundaries})
          :checkpoint -> Map.put(cache, :resource_mesh, {segments, boundaries})
          _ -> cache
        end

      cache =
        if opts[:tail] do
          cache =
            cache
            |> Map.put(:audit_terminal_bounds, true)
            |> Map.put(:idle_battery_source, {sample, refinement})
            |> put_in([:resource, :prepared], %{asset.id => models})

          if opts[:tail] == :route do
            energy =
              Orbital.MissionReference.ReferenceResolution.IdleBattery.prepare_route(
                asset,
                policy,
                refinement,
                cache
              )

            Map.merge(cache, %{
              battery_checkpoints: true,
              proposal_bounds: %{asset.id => %{energy: energy}}
            })
          else
            cache
          end
        else
          cache
        end

      ReplayCache.run(opts[:fold] == :checkpoint, fn ->
        Budget.with_admission(%{replay_evaluations: opts[:admission] || 100_000}, fn ->
          outcome =
            try do
              {:ok, report, next} =
                Runner.sampled(
                  asset,
                  segments,
                  boundaries,
                  models,
                  policy,
                  sample,
                  cache,
                  opts[:tail] == :idle
                )

              {report, next.resource.evaluations, next[:resource_prefix]}
            rescue
              e in Orbital.MissionAnalysis.Admission.Rejection -> {:rejected, e}
            catch
              {:resource_evaluation_failed, reason, c} -> {reason, c.resource.evaluations}
              :planning_work_budget_exhausted -> :exhausted
            end

          keys =
            for {{Budget, key}, v} <- Process.get(), key != :stage_times, into: %{}, do: {key, v}

          {outcome, keys}
        end)
      end)
    end

    defp compare(f, scene, opts) do
      expected = replay(f, scene, false, opts)
      actual = replay(f, scene, true, opts)
      assert actual === expected

      assert :erlang.term_to_binary(actual, [:deterministic]) ==
               :erlang.term_to_binary(expected, [:deterministic])

      actual
    end

    defp prepared(id, module, config, asset, scene) do
      {:ok, session, _} = module.prepare(asset, scene, config)

      %{
        id: id,
        module: module,
        session: session,
        initial: module.initial(session),
        assumptions: %{},
        boundary_status: :complete
      }
    end

    defp wheels(n, limit) do
      axes = Enum.take([[1, 0, 0], [0, 1, 0], [0, 0, 1], [0.6, 0.8, 0]], n)

      %{
        "wheel_axes_body" => axes,
        "inertia_tensor_kg_m2" => [[50, 0, 0], [0, 50, 0], [0, 0, 50]],
        "initial_momentum_nms" => Enum.take([0.08, -0.12, 0.15, 0.04], n),
        "momentum_capacity_nms" => List.duplicate(limit, n),
        "max_motor_torque_nm" => List.duplicate(0.18, n),
        "disturbance_torque_body_nm" => [0, 0, 0.001],
        "max_unload_torque_body_nm" => [0, 0, 0.01],
        "unload_modes" => %{"dump" => %{"external_torque_body_nm" => [0, 0, -0.01]}}
      }
    end

    defp mixed_segment(a, b, phase, load, unload) do
      s = segment(a, b, load, "hold")

      params = %{
        "power_load_w" => load,
        "thermal_heat_w" => 2,
        "thermal_rejection_w_k" => 0,
        "data_rate_bit_s" => 1,
        "momentum_unloading" => unload
      }

      Map.merge(s, %{
        phase: phase,
        activity_type: if(unload, do: "momentum_unload"),
        mode: %{"name" => if(unload, do: "dump", else: "normal"), "parameters" => params}
      })
    end

    # Require a trajectory handle so omitting the contact source in
    # compare/3 really does exercise scalar replay even for insulated nodes.
    defp with_dark_surface(c) do
      env =
        config()["generation"]
        |> Map.take(~w(shadow_model solar_radius_km event_search))
        |> Map.merge(%{
          "irradiance_w_m2" => 1361,
          "albedo" => 0,
          "olr_w_m2" => 0,
          "space_temperature_k" => 3
        })

      Map.merge(c, %{
        "environment" => env,
        "surfaces" => [
          %{
            "node" => "bus",
            "normal_body" => [1, 0, 0],
            "area_m2" => 1,
            "absorptivity" => 0,
            "emissivity" => 0
          }
        ]
      })
    end

    test "roundoff beyond the exact reach still resolves a crossing", %{scene: scene} do
      alias Orbital.MissionAnalysis.Resource.ThermalNetwork
      f = {asset, _, a, b} = fixture(scene, false, 30)
      # Exact rise 4.5 ulps, threshold 5 ulps, two numerical half steps
      # each round the two stage increments to 2 and 1 ulps.
      ulp = :math.pow(2, -44)

      node = %{
        "id" => "bus",
        "initial_temperature_k" => 300.0,
        "heat_capacity_j_k" => 1.0,
        "survival" => [150, 500],
        "operating" => [200, 300 + 5 * ulp]
      }

      c = %{
        "nodes" => [node, Map.put(node, "id", "passive")],
        "surfaces" => [],
        "heaters" => [],
        "couplings" => [],
        "absolute_tolerance_k" => 0.5,
        "max_substeps_per_interval" => 8,
        "phase_heat_w" => %{"hold" => %{}}
      }

      net = prepared("net", ThermalNetwork, with_dark_surface(c), asset, scene)

      segment =
        update_in(
          mixed_segment(a, b, "hold", 0, false),
          [:mode, "parameters"],
          &Map.merge(&1, %{
            "network_heat_w" => %{"bus" => 4.5 * ulp / 30},
            "network_operating" => ["bus"],
            "network_rejection_w_k" => %{}
          })
        )

      opts = [models: fn _ -> [net] end, segments: [segment], steps: [30.0]]
      {result, timing} = Budget.with_stage_times(fn -> compare(f, scene, opts) end)
      assert {{%{"status" => "violated"}, _, _}, _} = result
      assert Map.fetch!(timing, "thermal_fallback_dense_limit_hold") == 1
      input = Map.put(segment, :interval_start_s, 0.0)
      net = prepared("net", ThermalNetwork, c, asset, scene)
      {:ok, x, _} = ThermalNetwork.step(net.initial, input, 30.0, net.session)
      hot = x["thermal_history"]["bus"]["limits"]["thermal_bus_operating_hot"]
      assert hot["method"] == "resolved"
      assert hot["outside_s"] > 0 and hot["first_crossing_s"] > 0
    end

    test "native replay returns a reachable interior limit to the dense search", %{scene: scene} do
      alias Orbital.MissionAnalysis.Resource.ThermalNetwork
      f = {asset, _, a, b} = fixture(scene, false, 1020)

      bus = %{
        "id" => "bus",
        "initial_temperature_k" => 400,
        "heat_capacity_j_k" => 100,
        "survival" => [150, 500],
        "operating" => [200, 450],
        "sink" => %{"temperature_k" => 280, "conductance_w_k" => 1}
      }

      payload = %{
        "id" => "payload",
        "initial_temperature_k" => 280,
        "heat_capacity_j_k" => 100,
        "survival" => [150, 500],
        "operating" => [200, 310]
      }

      c = %{
        "nodes" => [bus, payload],
        "surfaces" => [],
        "heaters" => [],
        "couplings" => [
          %{"from" => "bus", "to" => "payload", "conductance_w_k" => 2, "exchange_area_m2" => 0}
        ],
        "absolute_tolerance_k" => 0.00001,
        "max_substeps_per_interval" => 1024,
        "phase_heat_w" => %{"hold" => %{}}
      }

      net = prepared("net", ThermalNetwork, with_dark_surface(c), asset, scene)

      for {active, expected} <- [{["payload"], "violated"}, {[], "supported"}] do
        segment = mixed_segment(a, b, "hold", 0, false)

        segment =
          update_in(
            segment,
            [:mode, "parameters"],
            &Map.merge(&1, %{
              "network_heat_w" => %{},
              "network_operating" => active,
              "network_rejection_w_k" => %{}
            })
          )

        opts = [models: fn _ -> [net] end, segments: [segment], steps: [1020.0]]
        {actual, times} = Budget.with_stage_times(fn -> compare(f, scene, opts) end)
        assert {{%{"status" => ^expected}, _, _}, _} = actual
        assert Map.get(times, "thermal_native", 0) == if(active == [], do: 1, else: 0)

        if active != [] do
          # Trace the hot excursion through its exit, with operating checks
          # active only in the first and last holds.
          middle = put_in(segment, [:mode, "parameters", "network_operating"], [])

          holds = [
            %{segment | stop: a + 200},
            %{middle | start: a + 200, stop: a + 210},
            %{segment | start: a + 210}
          ]

          opts = Keyword.merge(opts, steps: [10.0], segments: holds)
          {result, profile} = Budget.with_stage_times(fn -> compare(f, scene, opts) end)
          assert {{%{"status" => "violated"}, _, _}, _} = result
          assert Map.fetch!(profile, "thermal_native_dense") > 0
          assert Map.fetch!(profile, "thermal_fallback_dense_limit_hold") >= 1
        end
      end
    end

    test "network replay matches the scalar controller, implicit solve, budgets and prefix", %{
      scene: scene
    } do
      alias Orbital.MissionAnalysis.Resource.ThermalNetwork
      :rand.seed(:exsss, {13, 18, 27})
      f = {asset, _, a, b} = fixture(scene, false, 90)

      env =
        config()["generation"]
        |> Map.take(~w(shadow_model solar_radius_km event_search))
        |> Map.merge(%{
          "irradiance_w_m2" => 1361,
          "albedo" => 0.3,
          "olr_w_m2" => 237,
          "space_temperature_k" => 3
        })

      for paired <- [true, false], i <- 1..8 do
        nodes =
          for id <- ~w(pack bus),
              do: %{
                "id" => id,
                "initial_temperature_k" => if(id == "pack", do: 280, else: 285),
                "heat_capacity_j_k" => 100 + :rand.uniform(100),
                "survival" => [150, 500],
                "operating" => [200, if(i == 3, do: 281, else: 450)]
              }

        c = %{
          "nodes" => nodes,
          "couplings" => [
            %{"from" => "pack", "to" => "bus", "conductance_w_k" => 2, "exchange_area_m2" => 0.02}
          ],
          "surfaces" => [
            %{
              "normal_body" => [1, 0, 0],
              "node" => "bus",
              "area_m2" => 0.12,
              "absorptivity" => 0.3,
              "emissivity" => 0.8
            }
          ],
          "environment" => env,
          "heaters" => [],
          "absolute_tolerance_k" => 0.00001,
          "max_substeps_per_interval" => if(i == 4, do: 1, else: 256),
          "phase_heat_w" => %{"hold" => %{}, "activity" => %{}}
        }

        c =
          if paired,
            do:
              Map.merge(c, %{
                "battery_resource_id" => "store",
                "heaters" => [
                  %{
                    "id" => "strip",
                    "node" => "pack",
                    "on_k" => 280,
                    "off_k" => 281,
                    "initially_on" => false,
                    "power_w" => 15
                  }
                ]
              }),
            else: c

        net = prepared("net", ThermalNetwork, c, asset, scene)

        segments =
          for {l, r, phase} <- [
                {a, a + 50, "hold"},
                {a + 50, a + 55, "activity"},
                {a + 55, b, "hold"}
              ] do
            update_in(
              mixed_segment(l, r, phase, 12, false),
              [:mode, "parameters"],
              &Map.merge(&1, %{
                "network_heat_w" => %{"bus" => 10},
                "network_rejection_w_k" => %{},
                "network_operating" => ["pack"]
              })
            )
          end

        opts = [
          models: fn battery -> if paired, do: [battery, net], else: [net] end,
          segments: segments,
          steps: [15.0, 4.0],
          fold: :append,
          max: if(i == 6, do: 16)
        ]

        if paired do
          linked =
            prepared("net", ThermalNetwork, Map.put(c, "battery_node", "pack"), asset, scene)

          circuit_opts =
            Keyword.merge(opts,
              models: fn battery -> [battery, linked] end,
              config: Map.delete(circuit(config()), "temperature_k")
            )

          {_, stages} = Budget.with_stage_times(fn -> compare(f, scene, circuit_opts) end)
          if i == 1, do: assert(Map.get(stages, "thermal_native", 0) > 0)
        end

        {result, timing} = Budget.with_stage_times(fn -> compare(f, scene, opts) end)
        if i == 1, do: assert(Map.get(timing, "thermal_native", 0) > 0)

        if i == 1 do
          {{%{"status" => "supported"}, _, prefix}, _} = result
          compare(f, scene, Keyword.put(opts, :prefix, prefix))

          if paired do
            battery = prepared("store", Battery, config(), asset, scene)
            assert ThermalNetwork.contact_model(net, [net, battery]) == battery
            assert ThermalNetwork.contact_model(net, [battery, net]) == battery

            other =
              update_in(net, [:session, :illumination, :search, "time_tolerance_s"], &(&1 / 2))

            assert ThermalNetwork.contact_model(other, [battery, other]) == other
          end

          if paired do
            # In umbra the 12 W baseline draws 0.375 Wh. A single 15 s heater
            # interval adds 0.078125 Wh after discharge losses.
            near_reserve = Keyword.put(opts, :config, Map.put(config(), "initial_wh", 8.41))

            cold =
              prepared(
                "net",
                ThermalNetwork,
                put_in(c, ["heaters", Access.at(0), "on_k"], 200),
                asset,
                scene
              )

            control = Keyword.put(near_reserve, :models, fn battery -> [battery, cold] end)

            assert {{%{"status" => "supported", "models" => [model]}, _, _}, _} =
                     compare(f, scene, control)

            assert_in_delta hd(model["levels"])["state_extrema"]["energy_wh"]["min"],
                            8.035,
                            1.0e-10

            assert {{%{"status" => "violated", "models" => [heated]}, _, _}, _} =
                     compare(f, scene, near_reserve)

            extrema = hd(heated["levels"])["state_extrema"]
            assert extrema["heater_energy_j"]["max"] >= 225
            assert extrema["energy_wh"]["min"] < 8

            # Record the first failing edge, then continue the same reserve
            # excursion on the original grid without losing evidence.
            long =
              near_reserve
              |> Keyword.put(:steps, [1.0])
              |> Keyword.put(:config, Map.put(config(), "initial_wh", 8.02))

            {resumed, stats} = Budget.with_stage_times(fn -> compare(f, scene, long) end)
            assert {{%{"status" => "violated", "models" => [pair]}, _, _}, _} = resumed
            assert is_map(hd(pair["levels"])["first_issue"])
            assert Map.fetch!(stats, "thermal_native_below_reserve") > 60
            assert Map.fetch!(stats, "thermal_fallback_battery_check_hold") >= 1
            assert Map.fetch!(stats, "thermal_eclipse_heating") > 0
          end
        end
      end
    end

    test "mixed replay preserves each session, evidence and charges across orders and limits", %{
      scene: scene
    } do
      :rand.seed(:exsss, {31, 57, 87})
      f = {asset, _, a, b} = fixture(scene, false, 90)
      second = prepared("reserve", Battery, Map.put(config(), "initial_wh", 17), asset, scene)

      recorder =
        prepared(
          "data",
          DataStorage,
          %{"capacity_bit" => 100, "max_write_bit_s" => 4, "max_read_bit_s" => 4},
          asset,
          scene
        )

      thermal =
        prepared(
          "heat",
          Thermal,
          %{
            "initial_temperature_k" => 300,
            "heat_capacity_j_k" => 100,
            "sink_temperature_k" => 280,
            "conductance_w_k" => 1,
            "minimum_temperature_k" => 200,
            "maximum_temperature_k" => 330,
            "phase_heat_w" => %{"hold" => 1}
          },
          asset,
          scene
        )

      for i <- 1..36 do
        w =
          prepared(
            "wheels",
            ReactionWheels,
            wheels(3 + rem(i, 2), Enum.random([0.1, 0.18, 10])),
            asset,
            scene
          )

        extra = Enum.take_random([second, recorder, thermal], rem(i, 4))
        extra = if rem(i, 7) == 0, do: [%{second | boundary_status: :unknown}], else: extra
        models = Enum.shuffle([w, :battery | extra])
        t = a + :rand.uniform(45)

        segments = [
          mixed_segment(a, t, "hold", Enum.random([12, 9000]), false),
          mixed_segment(t, t + 5, "activity", 20, rem(i, 2) == 0),
          mixed_segment(t + 5, b, "hold", 12, false)
        ]

        edge = a + :rand.uniform() * 80
        <<bits::64>> = <<edge::float>>
        <<adjacent::float>> = <<bits + 1::64>>

        opts = [
          models: fn battery -> Enum.map(models, &if(&1 == :battery, do: battery, else: &1)) end,
          segments: segments,
          steps: Enum.random([[1.0], [7, 2.5]]),
          edges: if(rem(i, 8) == 0, do: [edge, adjacent], else: [edge, trunc(t)]),
          limit: if(rem(i, 9) == 0, do: 3),
          max: if(rem(i, 5) == 0, do: :rand.uniform(100))
        ]

        compare(f, scene, opts)
      end
    end

    test "wheel batches retain exact rotations, margins, first failures and budget limits", %{
      scene: scene
    } do
      :rand.seed(:exsss, {400, 182, 79})
      f = {asset, _, a, b} = fixture(scene, false, 90)

      for n <- [3, 4], _ <- 1..8 do
        q = for _ <- 1..4, do: :rand.uniform() - 0.5

        hold =
          segment(a, b, 12, "hold", %{"quaternion_wxyz" => q}) |> Map.put(:activity_type, nil)

        wheel = prepared("array", ReactionWheels, wheels(n, 10), asset, scene)

        opts = [
          models: fn battery -> [wheel, battery] end,
          segments: [hold],
          steps: [1.0],
          edges: [a + 1.25, a + 35.5]
        ]

        {_, times} = Budget.with_stage_times(fn -> compare(f, scene, opts) end)
        assert times["wheels_native_hold"] == 92
        assert times["battery_native_hold"] == 92
      end

      hold = mixed_segment(a, b, "hold", 12, false)
      wheel = prepared("array", ReactionWheels, wheels(3, 0.18), asset, scene)
      opts = [models: fn battery -> [battery, wheel] end, segments: [hold]]

      {{{%{"models" => [_, array]}, _, _}, _}, times} =
        Budget.with_stage_times(fn -> compare(f, scene, opts) end)

      assert array["status"] == "violated"
      assert hd(array["levels"])["first_issue"]["starts_at_s"] > a
      assert Map.has_key?(times, "wheels_kernel")
      refute Map.has_key?(times, "wheels_native_hold")

      for budget <- [90, 91, 92, 100, 181, 182], key <- [:admission, :max] do
        compare(f, scene, [{key, budget} | opts])
      end
    end

    test "identity holds preserve signed zeros and minimax stays scalar", %{scene: scene} do
      f = {asset, _, a, b} = fixture(scene, false, 90)

      hold =
        segment(a, b, 12, "hold", %{"quaternion_wxyz" => [1, 0, 0, 0]})
        |> Map.put(:activity_type, nil)

      for {n, law} <- [{3, "pseudoinverse"}, {4, "pseudoinverse"}, {4, "minimax"}],
          zero <- [0, -0.0] do
        cfg =
          Map.merge(wheels(n, 10), %{
            "initial_momentum_nms" => List.duplicate(zero, n),
            "disturbance_torque_body_nm" => [0, 0, 0],
            "allocation" => law
          })

        wheel = prepared("array", ReactionWheels, cfg, asset, scene)

        {_, times} =
          Budget.with_stage_times(fn ->
            compare(f, scene, models: fn battery -> [battery, wheel] end, segments: [hold])
          end)

        assert times["wheels_native_hold"] == if(law == "minimax", do: nil, else: 90)
      end
    end

    test "a terminal hold keeps the slew endpoint's normalization order", %{scene: scene} do
      alias Orbital.Attitude.Motion
      alias Orbital.Foundation.Quaternion
      f = {asset, _, a, b} = fixture(scene, false, 90)

      start = %{
        "epoch_s" => a,
        "quaternion_wxyz" => [1, 0, 0, 0],
        "angular_velocity_inertial_deg_s" => [0, 0, 0]
      }

      dest = %{start | "epoch_s" => b, "quaternion_wxyz" => [5, 15, 20, 8]}
      limits = %{max_rate_deg_s: 10, max_accel_deg_s2: 5, settling_s: 0}
      {:ok, plan} = Motion.transition(start, dest, limits, :terminal)
      q = Motion.at_epoch(plan, b - 1).quaternion
      refute Quaternion.new!(q) === Quaternion.new!(Quaternion.new!(q))

      segments =
        for phase <- plan["phases"], phase["ends_after_s"] > phase["starts_after_s"] do
          first = a + phase["starts_after_s"]
          last = a + phase["ends_after_s"]

          %{
            mixed_segment(first, last, phase["kind"], 12, false)
            | profile: Orbital.Attitude.Profile.motion(plan),
              replay_identity: {:motion, a, phase, plan["phases"]}
          }
        end

      cfg = Map.put(wheels(3, 100), "max_motor_torque_nm", [100, 100, 100])
      wheel = prepared("array", ReactionWheels, cfg, asset, scene)
      battery_config = Map.put(config(), "phase_load_w", Map.new(segments, &{&1.phase, 0}))

      {_, times} =
        Budget.with_stage_times(fn ->
          compare(f, scene,
            config: battery_config,
            models: fn battery -> [wheel, battery] end,
            segments: segments
          )
        end)

      assert Map.fetch!(times, "wheels_native_hold") > 0
    end

    test "append prefixes are independent of sibling reuse, rejection and changed boundaries", %{
      scene: scene
    } do
      f = {asset, _, a, b} = fixture(scene, false, 90)
      wheel = prepared("array", ReactionWheels, wheels(3, 10), asset, scene)

      recorder =
        prepared(
          "data",
          DataStorage,
          %{"capacity_bit" => 500, "max_write_bit_s" => 4, "max_read_bit_s" => 4},
          asset,
          scene
        )

      prefix = [
        mixed_segment(a, a + 30, "hold", 12, false),
        mixed_segment(a + 30, a + 40, "activity", 12, false)
      ]

      opts = [
        models: fn battery -> [wheel, recorder, battery] end,
        steps: [5, 1],
        segments: prefix ++ [mixed_segment(a + 40, b, "hold", 12, false)]
      ]

      {{cold, count, _}, _} = replay(f, scene, false, opts)
      {{^cold, ^count, labels}, _} = replay(f, scene, true, [fold: :append] ++ opts)
      assert map_size(labels) == 4

      for load <- [12000, 12], edges <- [[], [a + 2.25]] do
        segments = prefix ++ [mixed_segment(a + 40, b, "hold", load, false)]
        args = [segments: segments, edges: edges] ++ opts
        {{expected, n, _}, _} = replay(f, scene, false, args)

        {{{^expected, m, _}, _}, times} =
          Budget.with_stage_times(fn ->
            replay(f, scene, true, [prefix: labels, fold: :append] ++ args)
          end)

        if edges == [] do
          assert times["battery_intervals_reused"] == 48
          assert times["wheels_intervals_reused"] == 48
          assert n - m == 100
        else
          assert n == m
        end
      end
    end

    test "a full eclipse exit, clipping and prefix evidence match every fold", %{scene: scene} do
      for checkpoint <- [false, true, :cubic] do
        f = fixture(scene, checkpoint, 2400)

        for fold <- [:plain, :append, :checkpoint] do
          {result, times} =
            Budget.with_stage_times(fn ->
              compare(f, scene, fold: fold, edges: [elem(f, 2) + 5.25])
            end)

          assert times["battery_native_hold"] == 2396

          assert {{%{"status" => "supported", "models" => [%{"levels" => [level]}]}, 2402, _}, _} =
                   result

          assert level["state_extrema"]["energy_wh"]["max"] === 50
          assert level["state_extrema"]["curtailed_wh"]["max"] > 0
        end
      end
    end

    test "moving phase clocks and panel rotations reproduce the scalar accumulator", %{
      scene: scene
    } do
      f = {_, _, a, b} = fixture(scene, true, 2400)

      config =
        Map.merge(config(), %{"max_charge_bus_w" => 200, "max_discharge_bus_w" => 50})
        |> put_in(["generation", "max_array_input_w"], 2000)
        |> put_in(
          ["phase_load_w"],
          Map.new(~w(hold activity slew_accelerate slew_cruise slew_decelerate), &{&1, 0})
        )

      :rand.seed(:exsss, {42, 91, 73})

      phases =
        for i <- 0..59 do
          v = for _ <- 1..3, do: :rand.uniform() * 2 - 1
          acc = for _ <- 1..3, do: :rand.uniform() * 0.08 - 0.04
          kind = Enum.at(~w(slew_accelerate slew_cruise slew_decelerate), rem(i, 3))
          start = :rand.uniform() * 500

          segment(a + i * 40, a + (i + 1) * 40, 12, kind, %{
            "starts_after_s" => start,
            "ends_after_s" => start + 40,
            "angular_velocity_inertial_deg_s" => v,
            "angular_acceleration_inertial_deg_s2" => if(rem(i, 3) == 1, do: [0, 0, 0], else: acc)
          })
        end

      {_, circuit_times} =
        Budget.with_stage_times(fn ->
          compare(f, scene, config: circuit(config), segments: phases, steps: [4.0])
        end)

      assert Map.get(circuit_times, "battery_native_slew_accelerate", 0) > 0

      {_, times} =
        Budget.with_stage_times(fn ->
          compare(f, scene,
            config: config,
            segments: phases,
            edges: [a + 0.0000003, b - 0.0000003]
          )
        end)

      for k <- ~w(slew_accelerate slew_cruise slew_decelerate),
          do: assert(times["battery_native_" <> k] >= 760)
    end

    test "the first violation hands the untouched suffix back to scalar evidence", %{scene: scene} do
      f = fixture(scene, false, 90)

      for config <- [
            Map.put(config(), "reserve_wh", 34),
            Map.put(config(), "max_discharge_bus_w", 10),
            Map.merge(config(), %{"initial_wh" => 1, "reserve_wh" => 0})
          ] do
        {result, times} =
          Budget.with_stage_times(fn -> compare(f, scene, config: config, load: 360) end)

        assert times["resource_prefix_stop"] > 0
        assert {{%{"status" => "violated"}, 91, _}, _} = result
      end
    end

    test "active work and shared worker accounts preserve partial failures and debits", %{
      scene: scene
    } do
      f = fixture(scene, false, 90)

      for n <- [10, 80, 81, 91], scope <- [:worker, :work] do
        run = fn native ->
          work = fn -> replay(f, scene, native, []) end

          case scope do
            :work ->
              Budget.run(true, %{"max_evaluations" => n}, fn ->
                send(self(), work.())
                {:error, :finished}
              end)

              assert_received result
              result

            :worker ->
              cells = :atomics.new(4, [])
              counter = {node(), cells, n, %{"resource" => n}}
              {outcome, keys} = Budget.with_worker_counters(counter, work)
              {outcome, Map.delete(keys, :fleet), for(i <- 1..4, do: :atomics.get(cells, i))}
          end
        end

        {actual, times} = Budget.with_stage_times(fn -> run.(true) end)
        assert actual === run.(false)
        refute times["battery_native_hold"]
      end
    end

    test "unknown, custom, uncovered and incompatible inputs defer to scalar replay", %{
      scene: scene
    } do
      {asset, refinement, a, b} = fixture(scene, false, 90)
      {:ok, session, _} = Battery.prepare(asset, scene, config())
      sample = refinement.state_at
      cache = %{contact_source: {sample, refinement}}

      policy = %{
        resources: %{compact_replay: true},
        horizon: %{start: Epoch.new!(a, :utc), stop: Epoch.new!(b, :utc)}
      }

      m = %{module: Battery, session: session, boundary_status: :complete}
      assert NativeBattery.prepare(asset, m, policy, sample, cache)

      refute NativeBattery.prepare(
               asset,
               m,
               put_in(policy.resources.compact_replay, false),
               sample,
               cache
             )

      refute NativeBattery.prepare(asset, m, policy, fn _, _ -> :unknown end, cache)

      for other <- [
            %{session | generation_module: __MODULE__},
            %{session | generation_module: Orbital.MissionAnalysis.Resource.Generation.Declared},
            %{session | known_parameters: false},
            put_in(session.generation_session.shadow_model, "cylindrical_point_sun"),
            put_in(session.generation_session.coverage, {a, b - 1})
          ] do
        refute NativeBattery.prepare(asset, %{m | session: other}, policy, sample, cache)
      end
    end

    test "resource and admission limits debit exactly the same prefix", %{scene: scene} do
      f = fixture(scene, false, 90)

      for cap <- [1, 38, 80, 81, 90, 91], key <- [:max, :admission] do
        compare(f, scene, [{key, cap}])
      end

      assert {{%{"status" => "unknown"}, 0, _}, %{admission: {0, _}}} =
               compare(f, scene, limit: 89)
    end
  else
    test "the optional library is absent by default" do
      assert_raise ErlangError, fn ->
        Orbital.MissionAnalysis.Native.KernelV11.stats({0.0, 1.0, 1.0}, <<>>)
      end
    end
  end
end
