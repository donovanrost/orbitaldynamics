defmodule Orbital.MissionReference.Opportunity.IlluminationBatchTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.MissionAnalysis.Evaluation
  alias Orbital.Reflector.Models.Illumination

  setup_all do
    if stale = System.get_env("ORBITAL_TEST_STALE_ILLUMINATION_NIF") do
      assert_raise MatchError, fn -> Illumination.Native.load!(stale) end
      refute Illumination.Native.available()
    end

    if path = System.get_env("ORBITAL_TEST_ILLUMINATION_NIF"), do: Illumination.Native.load!(path)
    :ok
  end

  if System.get_env("ORBITAL_TEST_ILLUMINATION_NIF") do
    alias Orbital.Astro.{Scenario, SphericalScene}
    alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
    alias Orbital.Events.EventSearch.Source
    alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector, Vector3}
    alias Orbital.MissionAnalysis.{Asset, Resource.Generation.SolarArray}
    alias Orbital.MissionReference.{ReferenceResolution.RefinedScreen, TrajectoryBlocks}

    defp contact_scene do
      {:ok, dataset} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())

      SphericalScene.new!(
        CentralBody.earth(),
        Frame.earth_inertial_j2000(),
        :utc,
        {CachedEnvironment, dataset}
      )
    end

    defp solar(scene) do
      %{
        scene: scene,
        shadow_model: "finite_sun",
        solar_radius: 696_000.0,
        search: %{
          "max_check_step_s" => 20,
          "time_tolerance_s" => 0.01,
          "max_iterations" => 64,
          "max_evaluations" => 100_000
        }
      }
    end

    defp orbit(scene, beta, duration) do
      t = scene.environment_config.coverage["starts_at_s"]
      epoch = Epoch.new!(t, :utc)
      {:ok, env} = CachedEnvironment.at(epoch, scene.environment_config)
      sun = List.to_tuple(env.sun_direction)
      axis = Vector3.cross(sun, {0, 0, 1})
      tangent = Vector3.scale(axis, 1 / Vector3.norm(axis))
      normal = Vector3.cross(tangent, sun)

      r =
        Vector3.add(
          Vector3.scale(sun, -7000 * :math.cos(beta)),
          Vector3.scale(normal, 7000 * :math.sin(beta))
        )

      v = Vector3.scale(tangent, :math.sqrt(scene.body.mu_km3_s2 / 7000))
      initial = StateVector.new!(r, v, epoch, scene.frame)

      Scenario.new!("contact", Spacecraft.new!("probe", 1), initial,
        duration_s: duration,
        output_step_s: 30
      )
    end

    defp contact_inputs(scene, scenario, checkpoints) do
      TrajectoryBlocks.with_store(fn directory ->
        {trajectory, table} =
          TrajectoryBlocks.propagate!(directory, scenario, 30, checkpoints, nil, nil)

        asset = Asset.new!("probe", trajectory, %{}, %{})
        table = TrajectoryBlocks.portable(table)

        {sample, _, lookup, _} =
          RefinedScreen.projectable!(
            [asset],
            30,
            scene,
            true,
            [],
            %{asset.id => table},
            nil,
            :deferred
          )

        [first, last] = trajectory.states

        source =
          Source.new!(fn t -> sample.(asset, t) end, first.epoch, last.epoch, scene.frame, %{})

        {%{state_at: sample, limb_lookup: lookup}, asset, source}
      end)
    end

    defp compare_contacts({refinement, asset, source}, session) do
      expected = SolarArray.search_boundaries(session, source)

      assert {:ok, _, report} =
               actual = RefinedScreen.solar_contacts(refinement, asset, session, source)

      assert actual === expected

      Enum.map(report["results"], &length(&1["events"]))
    end

    test "finite-Sun contacts preserve complete reports across the eclipse season and checkpoint boundaries" do
      scene = contact_scene()
      session = solar(scene)
      limb = :math.asin(scene.body.equatorial_radius_km / 7000)
      :rand.seed(:exsss, {91, 17, 22})

      angles =
        [0.0, limb, limb + 0.01] ++ for(_ <- 1..10, do: limb + 0.04 * (:rand.uniform() - 0.5))

      for beta <- angles do
        scenario = orbit(scene, beta, 3000)

        counts =
          for checkpoints <- [false, true] do
            inputs = contact_inputs(scene, scenario, checkpoints)
            compare_contacts(inputs, session)
          end

        assert [same, same] = counts
        if beta == limb, do: assert([1, 0, 0] = same)
        if beta == 0.0, do: assert([1, 1, 0] = same)
      end
    end

    test "an enlarged finite source switches inner contacts to annular containment" do
      scene = contact_scene()
      inputs = contact_inputs(scene, orbit(scene, 0.0, 3000), true)
      session = solar(scene)
      {:ok, env} = CachedEnvironment.at(elem(inputs, 2).start, scene.environment_config)
      distance = Vector3.norm(env.sun_position_km) + 7000
      equal = scene.body.equatorial_radius_km / 7000 * distance
      assert [1, 0, 1] = compare_contacts(inputs, %{session | solar_radius: equal * 1.01})
      assert [1, 1, 0] = compare_contacts(inputs, %{session | solar_radius: equal * 0.999})
    end

    test "near-zero endpoint margins and equal apparent radii defer to the scalar classifier" do
      scene = contact_scene()
      {refinement, asset, source} = contact_inputs(scene, orbit(scene, 0.0, 3000), false)
      session = solar(scene)

      for offset <- [0, 1080] do
        t = source.start.seconds_since_j2000 + offset
        {:ok, state} = Source.at(source, t)
        {:ok, env} = SphericalScene.environment_at(scene, state)
        ray = Vector3.subtract(env.sun_position_km, state.position_km)
        range = Vector3.norm(ray)
        r = Vector3.norm(state.position_km)

        separation =
          :math.acos(max(-1.0, min(1.0, -Vector3.dot(ray, state.position_km) / (range * r))))

        beta = :math.asin(scene.body.equatorial_radius_km / r)
        radius = range * :math.sin(abs(separation - beta))
        solar = %{session | solar_radius: radius}
        clipped = if offset == 0, do: source, else: %{source | stop: state.epoch}
        assert :fallback = RefinedScreen.solar_contacts(refinement, asset, solar, clipped)
        assert {:ok, _, _} = SolarArray.search_boundaries(solar, clipped)
      end
    end

    test "a pass entirely between checks stays undiscovered on the coarser grid" do
      scene = contact_scene()
      {refinement, asset, source} = contact_inputs(scene, orbit(scene, 1.11, 9000), true)
      first = Epoch.new!(source.start.seconds_since_j2000 + 3000, :utc)
      inputs = {refinement, asset, %{source | start: first}}
      session = solar(scene)
      assert [2, _, 0] = compare_contacts(inputs, session)

      assert [0, 0, 0] =
               compare_contacts(inputs, put_in(session.search["max_check_step_s"], 6000))
    end

    test "unsupported coverage, sampler, geometry and budgets defer the whole search" do
      scene = contact_scene()
      {refinement, asset, source} = contact_inputs(scene, orbit(scene, 0.0, 3000), false)
      session = solar(scene)

      for changed <- [
            put_in(session.search["max_evaluations"], 10),
            put_in(session.search["max_iterations"], 1),
            %{session | solar_radius: 2.0e8}
          ] do
        assert :fallback = RefinedScreen.solar_contacts(refinement, asset, changed, source)
        refute match?({:ok, _, _}, SolarArray.search_boundaries(changed, source))
      end

      replaced = %{refinement | state_at: fn _, _ -> {:unknown, :missing} end}
      assert :fallback = RefinedScreen.solar_contacts(replaced, asset, session, source)
      clipped = %{source | start: Epoch.new!(source.start.seconds_since_j2000 - 1, :utc)}
      assert :fallback = RefinedScreen.solar_contacts(refinement, asset, session, clipped)
    end

    test "native states preserve J2 and every fixed-frame packed field across anchor and day boundaries" do
      alias Orbital.Astro.SphericalScene
      alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
      alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector}
      alias Orbital.MissionReference.J2Sampler
      alias Illumination.{Indexed, Search, Native.KernelV5}

      {:ok, dataset} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())

      scene =
        SphericalScene.new!(
          CentralBody.earth(),
          Frame.earth_inertial_j2000(),
          :utc,
          {CachedEnvironment, dataset}
        )

      start = dataset.coverage["starts_at_s"]
      stop = dataset.coverage["ends_at_s"]

      anchors =
        for i <- 0..trunc((stop - start) / 30) do
          StateVector.new!(
            {6900.0, 200.0, -70.0},
            {-1.0, 6.75, -3.64},
            Epoch.new!(start + i * 30, :utc),
            scene.frame
          )
        end

      asset = %{id: "probe", trajectory: %{states: anchors}}
      sample = J2Sampler.new!([asset], scene.body, 30)
      source = Search.prepare(scene, anchors, 30)
      assert is_reference(source)
      refute Search.prepare(scene, anchors, 29)
      [a, b | _] = anchors
      refute Search.prepare(scene, [a, %{b | frame: Frame.earth_fixed()}], 30)
      refute Search.prepare(scene, [a, %{b | epoch: %{b.epoch | scale: :tai}}], 30)
      refute Search.prepare(%{scene | time_scale: :tai}, anchors, 30)
      {:ok, timeline} = SourceBoundProvider.timeline(dataset)
      offset = elem(elem(timeline.source.columns, 9), 0)
      cip = timeline.cip
      edges = [cip.first_tt_s - 32.184 - offset, cip.last_tt_s - 32.184 - offset]
      assert edges == [start, stop]

      boundaries =
        for i <- 0..trunc((stop - start) / 86400),
            dt <- [-0.125, -1.0e-6, 0.0, 1.0e-6, 0.125],
            t = start + i * 86400 + dt,
            t >= start and t <= stop,
            do: t

      grid = for i <- 0..trunc((stop - start) / 37), do: start + i * 37
      :rand.seed(:exsss, {17, 42, 9})
      random = for _ <- 1..2000, do: start + (stop - start) * :rand.uniform()
      # At this epoch LLVM combining sin and cos used to alter the last bit.
      times =
        [820_560_880.0, start + 29.999999, start + 30, start + 30.125] ++
          edges ++ boundaries ++ grid ++ random

      CachedEnvironment.with_epoch_cache(scene, fn ->
        for chunk <- Enum.chunk_every(times, 1024) do
          expected =
            for t <- chunk, into: <<>> do
              {:ok, s} = sample.(asset, t)
              {x, y, z} = s.position_km
              {:ok, row} = Indexed.pack_state(s, scene)
              <<x::float, y::float, z::float, row::binary>>
            end

          assert KernelV5.states(source, for(t <- chunk, into: <<>>, do: <<t::float-native>>)) ===
                   expected
        end
      end)
    end

    test "unsupported Earth orientation series stay with the reference sampler" do
      alias Orbital.Astro.Environment.{PackedTimeline, SourceBoundProvider}
      {:ok, d} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())
      {:ok, t} = SourceBoundProvider.timeline(d)
      columns = t.source.columns

      replace = fn k, x ->
        put_in(t.source.columns, put_elem(columns, k, put_elem(elem(columns, k), 1, x)))
      end

      for invalid <- [
            replace.(9, elem(elem(columns, 9), 0) + 1),
            replace.(7, :absent),
            replace.(2, nil),
            %{t | predicted: :reject},
            put_in(t.source.provenance.column_set, :bulletin_a)
          ] do
        assert PackedTimeline.pack_prepared(d, invalid) == :unsupported
      end
    end

    defp retained(asset, q, scene, refinement, policy) do
      Orbital.MissionAnalysis.discovery_pair(asset, q, scene, 30, refinement, policy)
      |> Orbital.MissionAnalysis.SparseDiscovery.retain(:summary)
    end

    test "the fused screen and batch search agree with independent full-day proofs and compact search" do
      alias Orbital.MissionAnalysis.{Screening, WindowRefinement}
      alias Orbital.MissionAnalysis.Opportunity.{Policy, Runner}
      alias Orbital.MissionReference.{ConstellationScaling, ReferenceResolution.RefinedScreen}

      {config, _} = ConstellationScaling.fleet_day_inputs!("illumination", 1, 32)

      mission =
        ReferenceMission.prepare_anchors!(%{config | "sample_step_s" => 30, "max_step_s" => 30})

      [asset] = mission.assets
      scene = mission.context

      policy =
        Policy.new!(
          max_check_step_s: 2,
          time_tolerance_s: 0.1,
          max_iterations: 32,
          max_evaluations: 50000,
          entry_margin_s: 0,
          exit_margin_s: 0
        )

      build = fn deferred ->
        {sampler, lookup, _, _} =
          RefinedScreen.projectable!(
            [asset],
            30,
            scene,
            true,
            mission.requests,
            %{},
            30,
            deferred,
            1
          )

        base =
          WindowRefinement.new!(
            state_at: sampler,
            tracking_lookback_s: 1,
            time_tolerance_s: 0.1,
            max_extra_evaluations: 512
          )

        %{
          base
          | screening: RefinedScreen,
            reference_screen: lookup,
            minimum_sample_count: 43201,
            summarize_empty_intervals: true,
            time_blocks: true,
            batch_scan: true
        }
      end

      native = build.(true)
      reference = build.(false)

      assert native.reference_screen.(native.state_at, scene, asset, :night_spans) ===
               reference.reference_screen.(reference.state_at, scene, asset, :night_spans)

      requests =
        for q <- mission.requests do
          {:ok, session, _} = Illumination.prepare(q, asset.capabilities[Illumination], scene)

          screen = fn r ->
            proofs =
              for {a, b} <- Screening.certified_interiors(r, asset, session, q),
                  x = max(a, q.starts_at_s - 2),
                  y = min(b, q.ends_at_s + 2),
                  x < y,
                  do: {x, y}

            {Screening.exclusion(r, asset, session, q),
             Screening.candidate_intervals(r, asset, session, q), proofs,
             RefinedScreen.indexed_samples(r, asset, q, scene, 2, 43201)}
          end

          assert screen.(native) === screen.(reference)
          {q, session}
        end

      select = Screening.projected_selector(native, [asset], mission.requests, scene)
      {selected, plans} = select.(asset, %{native | plan_pairs: true})
      assert selected == select.(asset, reference)
      assert map_size(plans) > 0
      planned = %{native | pair_plans: plans}

      for q <- selected do
        {session, assumptions, spans} = Map.fetch!(plans, q.id)

        assert {:ok, ^session, ^assumptions} =
                 Illumination.prepare(q, asset.capabilities[Illumination], scene)

        assert spans === Screening.candidate_intervals(reference, asset, session, q)

        assert RefinedScreen.indexed_samples(planned, asset, q, scene, 2, 43201) ==
                 RefinedScreen.indexed_samples(reference, asset, q, scene, 2, 43201)
      end

      candidates = mission.requests

      production = %{
        policy
        | time_tolerance_s: 0.01,
          entry_margin_s: 0.5,
          exit_margin_s: 0.5,
          max_iterations: 64
      }

      for controls <- [
            policy,
            production,
            %{production | entry_margin_s: 1.0e-10},
            %{production | exit_margin_s: 3600}
          ] do
        results = Screening.search_batch(planned, asset, candidates, scene, controls)
        assert map_size(results) == length(candidates)
        accelerated = %{native | batch_results: results}

        evidence =
          for {q, s} <- requests do
            assert is_function(results[q.id], 1)
            {:ok, windows, _, e} = Runner.run(asset, q, s, reference, controls, :summary)
            {:ok, ^windows, _, fast} = Runner.run(asset, q, s, accelerated, controls, :summary)
            for k <- ~w(status total_evaluation_count), do: assert(fast[k] === e[k])
            assert (fast["fine_scanned_s"] || 0) === (e["fine_scanned_s"] || 0)

            if e["block_sample_counts"],
              do: assert(fast["block_sample_counts"] === e["block_sample_counts"])

            assert retained(asset, q, scene, accelerated, controls) ===
                     retained(asset, q, scene, reference, controls)

            fast
          end

        assert Enum.sum(Enum.map(evidence, & &1["total_evaluation_count"])) > 0
        reasons = for e <- evidence, w <- e["windows"], do: w["reason"]

        cond do
          controls.entry_margin_s == 1.0e-10 ->
            assert "timing_margin_below_epoch_resolution" in reasons

          controls.exit_margin_s == 3600 ->
            assert "removed_by_mission_timing_margins" in reasons

          true ->
            assert "accepted" in reasons
        end
      end

      # Narrow the query to one invisible cell. A precomputed decoder must
      # never override the reference exclusion, even if already present.
      start = hd(asset.trajectory.states).epoch.seconds_since_j2000

      {excluded, session} =
        Enum.find_value(requests, fn {q, s} ->
          narrow = %{q | starts_at_s: start, ends_at_s: start + 30}
          if Screening.exclusion(native, asset, s, narrow), do: {narrow, s}
        end)

      blocked = %{
        native
        | batch_results: %{excluded.id => fn _ -> flunk("decoded an excluded request") end}
      }

      assert {:ok, [], [],
              %{"status" => "excluded_by_visibility_bound", "total_evaluation_count" => 0}} =
               Runner.run(asset, excluded, session, blocked, policy, :summary)

      assert retained(asset, excluded, scene, blocked, policy) ===
               retained(asset, excluded, scene, reference, policy)

      for {limit, reason} <- [
            {%{policy | max_evaluations: 1}, :evaluation_budget},
            {%{policy | max_iterations: 1}, :iteration_limit}
          ] do
        limited = Screening.search_batch(native, asset, candidates, scene, limit)
        assert {:fallback, reason} in Map.values(limited)

        for {q, s} <- requests, match?({:fallback, _}, limited[q.id]) do
          assert Runner.run(asset, q, s, %{native | batch_results: limited}, limit, :summary) ===
                   Runner.run(asset, q, s, reference, limit, :summary)
        end
      end

      [{q, s} | _] = requests
      source = native.reference_screen.(native.state_at, scene, asset, :search_source)

      # Over 4096 complete observations but within one 100k evaluation
      # budget. The following small pair must also stay native.
      heavy = %{q | starts_at_s: start + 2, ends_at_s: start + 4112}
      light = %{heavy | id: "light", ends_at_s: start + 42}
      dense = %{native | screening: nil, tracking_lookback_s: 2, time_blocks: false}
      limit = %{production | max_evaluations: 100_000}

      inputs =
        for request <- [heavy, light],
            do: {request, s, [{request.starts_at_s, request.ends_at_s}], []}

      batch = Illumination.Search.run(source, inputs, dense, limit)

      for request <- [heavy, light] do
        assert is_function(batch[request.id], 1)
        {:ok, windows, _, expected} = Runner.run(asset, request, s, dense, limit, :summary)
        {:ok, ^windows, [], actual} = batch[request.id].(s)
        assert actual["total_evaluation_count"] === expected["total_evaluation_count"]
        if request == heavy, do: assert(actual["block_sample_counts"]["evaluated"] > 4096)
      end

      fallback = fn request, spans, controls ->
        Illumination.Search.run(source, [{request, s, spans, []}], native, controls)[request.id]
      end

      assert fallback.(%{q | starts_at_s: q.starts_at_s - 86401}, [], policy) ==
               {:fallback, :unsupported_source}

      assert fallback.(q, List.duplicate({q.starts_at_s, q.ends_at_s}, 4097), policy) ==
               {:fallback, :chunk_limit}

      assert fallback.(q, [{q.starts_at_s, q.ends_at_s}], %{
               policy
               | max_check_step_s: 0.00001,
                 time_tolerance_s: 0.000001
             }) == {:fallback, :epoch_resolution}
    end

    test "native certified interiors preserve window edges and scheduling with fewer evaluations" do
      alias Orbital.MissionReference.{Attitude.Reference, ConstellationScaling}
      {mission, study} = ConstellationScaling.clustered_inputs!(6)

      opts = [
        include_samples: false,
        refined_screen: true,
        discovery_sink: :summary,
        coarse_scan_s: 30,
        anchor_step_s: 30,
        discovery_workers: 2,
        time_blocks: true,
        sparse_grid_budget: 100_000_000
      ]

      dense = Reference.run!(mission, study, Keyword.put(opts, :certified_interiors, false))
      fast = Reference.run!(mission, study, opts)

      edges = fn report ->
        Enum.map(
          report["opportunities"],
          &Map.take(&1, ~w(id asset_id request_id starts_at_s ends_at_s))
        )
      end

      assert edges.(fast) == edges.(dense)

      assert fast["sparse_discovery"]["fine_scanned_pair_s"] <
               dense["sparse_discovery"]["fine_scanned_pair_s"]

      assert Enum.map(fast["opportunities"], & &1["sample_count"]) !=
               Enum.map(dense["opportunities"], & &1["sample_count"])

      for key <- ~w(selection_decisions activities) do
        without_counts = fn report ->
          Enum.map(report[key], fn row ->
            elem(pop_in(row, ["opportunity_evidence", "sample_count"]), 1)
          end)
        end

        assert without_counts.(fast) == without_counts.(dense)
      end

      assert fast["remaining_resource_budgets"] == dense["remaining_resource_budgets"]

      assert fast["sparse_discovery"]["opportunity_evaluation_count"] <
               dense["sparse_discovery"]["opportunity_evaluation_count"]
    end

    test "indexed wire bounds and fused callers preserve isolated table indices" do
      alias Illumination.{Batch, Indexed, Native.KernelV5}

      mission =
        ReferenceMission.load!("priv/studies/reference_illumination.json")
        |> ReferenceMission.prepare!()

      [asset] = mission.assets
      [request] = mission.requests

      {:ok, session, _} =
        Illumination.prepare(request, asset.capabilities[Illumination], mission.context)

      [s, p | _] = asset.trajectory.states
      {:ok, a} = Indexed.pack_state(s, session.scene)
      {:ok, b} = Indexed.pack_state(p, session.scene)
      site = Indexed.pack_site(session)
      work = <<1::32, 0::32, 0::32>>

      assert KernelV5.evaluate_one(a <> b, site, work) ===
               KernelV5.evaluate_indexed(a <> b, site, work)

      first = {self(), a <> b, site, work, 1}
      second_site = Indexed.pack_site(%{session | min_elevation: 12.0})
      second = {self(), b, second_site, <<0::32, 0::32, 0xFFFFFFFF::32>>, 1}

      assert Batch.fused([first, second]) ===
               KernelV5.evaluate_one(a <> b, site, work) <>
                 KernelV5.evaluate_one(b, second_site, elem(second, 3))

      assert {:error, :invalid_native_geometry} ==
               Batch.fused([put_elem(first, 3, <<2::32, 0::32, 0::32>>), second])

      for {states, sites, items} <- [
            {a <> <<0>>, site, work},
            {a, site <> <<0>>, work},
            {a, site, work <> <<0>>},
            {a, site, work},
            {a, site, :binary.copy(<<0::32, 0::32, 0xFFFFFFFF::32>>, 4097)}
          ] do
        assert_raise ArgumentError, fn -> KernelV5.evaluate_indexed(states, sites, items) end
      end
    end
  end

  test "indexed batches preserve positions, row-local errors, masks, and selected evidence" do
    p =
      ReferenceMission.load!("priv/studies/reference_illumination.json")
      |> ReferenceMission.prepare!()

    [asset] = p.assets
    [request] = p.requests
    {:ok, session, _} = Illumination.prepare(request, asset.capabilities[Illumination], p.context)
    [first, second | _] = asset.trajectory.states
    bad = %{first | position_km: {0, 0, 0}}
    descriptor = Illumination.batch_descriptor(session)
    work = [{0, 0, nil}, {2, 0, nil}, {1, 0, 0}, {1, 0, 2}, {0, 0, nil}]
    states = [first, second, bad]
    rows = Illumination.evaluate_indexed(descriptor, states, [session], work, [0, 2, 4])
    assert Enum.map(rows, & &1.index) == Enum.to_list(0..4)

    assert Enum.map(rows, & &1.status) == [
             :ok,
             :spacecraft_inside_reference_body,
             :ok,
             :spacecraft_inside_reference_body,
             :ok
           ]

    [a, b, c, d, e] = rows
    assert Map.delete(a, :index) === Map.delete(e, :index)
    assert b.known == 0 and d.passed == 0
    assert Bitwise.band(a.known, 192) == 0
    assert Bitwise.band(c.known, 192) == 192
    assert [a.evidence] === elem(Illumination.evaluate_batch([{first, nil}], session), 1)
    assert byte_size(c.margins) == length(Illumination.margin_columns()) * 8

    assert_raise ArgumentError, fn ->
      Illumination.evaluate_indexed(
        %{descriptor | time_system: :invalid},
        states,
        [session],
        work
      )
    end

    for invalid <- [
          [{3, 0, nil}],
          [{-1, 0, nil}],
          [{0, 1, nil}],
          [{0, 0, 3}],
          List.duplicate({0, 0, nil}, 4097)
        ] do
      assert_raise ArgumentError, fn ->
        Illumination.evaluate_indexed(descriptor, states, [session], invalid)
      end
    end
  end

  if System.get_env("ORBITAL_TEST_ILLUMINATION_NIF") do
    test "native and reference classifications agree over trajectory, priors and adjacent limits" do
      prepared =
        ReferenceMission.load!("priv/studies/reference_illumination.json")
        |> ReferenceMission.prepare!()

      [asset] = prepared.assets
      [request] = prepared.requests

      {:ok, session, _} =
        Illumination.prepare(request, asset.capabilities[Illumination], prepared.context)

      states = asset.trajectory.states
      descriptor = Illumination.batch_descriptor(session)

      work =
        Enum.flat_map(0..(length(states) - 1), fn
          0 -> [{0, 0, nil}]
          i -> [{i, 0, nil}, {i, 0, i - 1}]
        end)

      indices = Enum.to_list(0..(length(work) - 1))
      native = Illumination.evaluate_indexed(descriptor, states, [session], work, indices)

      reference =
        Illumination.evaluate_indexed(
          descriptor,
          states,
          [%{session | backend: :elixir}],
          work,
          indices
        )

      for {a, b} <- Enum.zip(native, reference), do: assert_parity(a, b)
      # Full diagnostics project signed guard margins from the selected backend.
      first = hd(states)

      source =
        Orbital.Events.EventSearch.Source.new!(
          fn _ -> {:ok, first} end,
          first.epoch,
          List.last(states).epoch,
          first.frame,
          %{}
        )

      {:ok, functions} = Illumination.opportunity_functions(session, source, 1)

      for {id, column} <- [{"spacecraft_sunlit", 3}, {"specular_geometry", 4}] do
        f = Enum.find(functions, &(&1.id == id))
        assert {:ok, value, nil, _} = Orbital.Events.EventSearch.Function.call(f, first)
        assert value === Enum.at(unpack(hd(native).margins), column)
      end

      c = Enum.at(native, 2)
      # A parameter threshold and each adjacent representable value exercise both comparisons.
      measured = c.evidence.metrics

      limits = [
        {:min_elevation, measured["elevation_deg"]},
        {:max_incidence, measured["mirror_incidence_deg"]},
        {:max_sun_elevation, measured["target_sun_elevation_deg"]},
        {:max_rate, measured["required_tracking_rate_deg_s"]},
        {:min_irradiance, measured["nominal_irradiance_w_m2"]},
        {:dimension, 0.05 * 1000 * measured["nominal_footprint_minor_km"]},
        {:target_radius, measured["nominal_footprint_minor_km"] / 2}
      ]

      for {field, value} <- limits, value != nil, threshold <- adjacent(value) do
        configured = Map.put(session, field, threshold)
        [actual] = Illumination.evaluate_indexed(descriptor, states, [configured], [{1, 0, 0}])

        [expected] =
          Illumination.evaluate_indexed(descriptor, states, [%{configured | backend: :elixir}], [
            {1, 0, 0}
          ])

        assert actual.backend == :rust and expected.backend == :elixir

        assert {actual.status, actual.known, actual.passed} ===
                 {expected.status, expected.known, expected.passed}

        for {{left, right}, {_, _, tol}} <-
              Enum.zip(
                Enum.zip(unpack(actual.margins), unpack(expected.margins)),
                Illumination.margin_columns()
              ) do
          assert abs(left - right) <= tol
        end
      end
    end

    defp assert_parity(a, b) do
      assert a.backend == :rust and b.backend == :elixir
      assert {a.index, a.status, a.known, a.passed} === {b.index, b.status, b.known, b.passed}

      for {{x, y}, {_, _, tol}} <-
            Enum.zip(
              Enum.zip(unpack(a.margins), unpack(b.margins)),
              Illumination.margin_columns()
            ) do
        assert abs(x - y) <= tol
      end

      for {k, v} <- a.evidence.metrics do
        ref = Map.fetch!(b.evidence.metrics, k)

        cond do
          is_number(v) -> assert abs(v - ref) <= 1.0e-9
          is_list(v) -> assert Enum.zip_with(v, ref, &(abs(&1 - &2) <= 1.0e-12)) |> Enum.all?()
          true -> assert v === ref
        end
      end
    end

    defp unpack(binary), do: for(<<v::float-64 <- binary>>, do: v)
    defp adjacent(value) when value == 0, do: [0.0, 5.0e-324, -5.0e-324]

    defp adjacent(value) do
      <<bits::64>> = <<value::float-64>>

      for b <- [bits - 1, bits, bits + 1] do
        <<v::float-64>> = <<b::64>>
        v
      end
    end
  end

  test "summary search preserves windows, failure evidence and every observation count" do
    alias Orbital.MissionAnalysis.Opportunity.{Policy, Runner}
    alias Orbital.MissionReference.{ConstellationScaling, ReferenceResolution}

    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6, 25)

    {:ok, prepared} =
      ReferenceResolution.prepare(
        mission,
        study["resolution_level"],
        [tracking_lookback_s: 1, time_tolerance_s: 0.01, max_extra_evaluations: 512],
        true
      )

    policy =
      Policy.new!(
        max_check_step_s: 2,
        time_tolerance_s: 0.1,
        max_iterations: 32,
        max_evaluations: 50000,
        entry_margin_s: 0,
        exit_margin_s: 0
      )

    asset = hd(prepared.assets)
    refinement = prepared.options[:window_refinement]

    comparisons =
      for request <- prepared.requests do
        {:ok, session, _} =
          Illumination.prepare(request, asset.capabilities[Illumination], prepared.context)

        {:ok, windows, all, evidence} =
          Runner.run(asset, request, session, refinement, policy, false)

        {:ok, ^windows, summary, ^evidence} =
          Runner.run(asset, request, session, refinement, policy, :summary)

        project = fn rows ->
          for row <- rows,
              do:
                {row["epoch_s"], row["feasible"],
                 for(check <- row["checks"], not check["passed"], do: check["id"])}
        end

        assert project.(all) === project.(summary)
        length(summary)
      end

    assert Enum.sum(comparisons) > 0
  end

  test "ordered batch margins match scalar evidence across shadow, missing lookback and an exact threshold" do
    prepared =
      ReferenceMission.load!("priv/studies/reference_illumination.json")
      |> ReferenceMission.prepare!()

    [request] = prepared.requests
    [asset] = prepared.assets

    {:ok, session, _} =
      Illumination.prepare(request, asset.capabilities[Illumination], prepared.context)

    states = asset.trajectory.states
    pairs = Enum.zip(states, [nil | states])
    {:ok, first} = Illumination.evaluate(hd(states), nil, session)
    elevation = first.metrics["elevation_deg"]
    by_epoch = Map.new(states, &{&1.epoch.seconds_since_j2000, &1})

    source =
      Orbital.Events.EventSearch.Source.new!(
        fn t -> {:ok, Map.fetch!(by_epoch, t)} end,
        hd(states).epoch,
        List.last(states).epoch,
        hd(states).frame,
        %{}
      )

    lookback = Enum.at(states, 1).epoch.seconds_since_j2000 - hd(states).epoch.seconds_since_j2000

    for threshold <- [elevation - 1.0e-10, elevation, elevation + 1.0e-10] do
      session = %{session | min_elevation: threshold}

      {:ok, evaluation, functions, lookup, decode, failures} =
        Illumination.compact_opportunity(session, source, lookback, true)

      for chunk <- Enum.chunk_every(pairs, 32) do
        {:ok, batch} = Illumination.evaluate_batch(chunk, session)
        assert length(batch) == length(chunk)
        {:ok, projected} = evaluation.scan_batch.(Enum.map(chunk, &elem(&1, 0)))

        for {row, {:ok, 1, nil, metadata}} <- Enum.zip(batch, projected) do
          metadata = Orbital.Artifact.JsonSafety.normalize_input!(metadata, "event metadata")
          expected = Evaluation.new!(row.checks, row.metrics)

          assert decode.(metadata) === %{
                   "checks" => expected.checks,
                   "metrics" => expected.metrics,
                   "feasible" => Evaluation.feasible?(expected)
                 }

          assert failures.(metadata) == for(c <- expected.checks, not c["passed"], do: c["id"])
          assert Enum.map(functions, &lookup.(metadata, &1.id)) === expected.checks
        end

        for {{state, prior}, row} <- Enum.zip(chunk, batch) do
          assert {:ok, Evaluation.new!(row.checks, row.metrics)} ===
                   Illumination.evaluate(state, prior, session)
        end
      end

      {:ok, [boundary]} = Illumination.evaluate_batch([hd(pairs)], session)
      check = Enum.find(boundary.checks, &(&1["id"] == "minimum_elevation_deg"))
      assert check["passed"] == elevation >= threshold
    end

    bad = %{hd(states) | position_km: {0, 0, 0}}

    assert {:error, :spacecraft_inside_reference_body} ==
             Illumination.evaluate_batch([{bad, nil}], session)
  end
end
