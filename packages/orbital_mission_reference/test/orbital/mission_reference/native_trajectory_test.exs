defmodule Orbital.MissionReference.NativeTrajectoryTest do
  use ExUnit.Case, async: false

  if path = System.get_env("ORBITAL_TEST_PLATFORM_NIF") do
    alias Orbital.MissionAnalysis.Native
    @path path
    setup_all do
      unless Native.available?(), do: Native.load!(@path)
      :ok
    end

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

        {%{screening: RefinedScreen, state_at: sample, path_state: lookup}, asset, source}
      end)
    end

    defp compare_contacts({refinement, asset, source}, session) do
      expected = SolarArray.search_boundaries(session, source)

      assert {:ok, _, report} =
               actual = SolarArray.solar_contacts(refinement, asset, session, source)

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
        assert :fallback = SolarArray.solar_contacts(refinement, asset, solar, clipped)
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
        assert :fallback = SolarArray.solar_contacts(refinement, asset, changed, source)
        refute match?({:ok, _, _}, SolarArray.search_boundaries(changed, source))
      end

      replaced = %{refinement | state_at: fn _, _ -> {:unknown, :missing} end}
      assert :fallback = SolarArray.solar_contacts(replaced, asset, session, source)
      clipped = %{source | start: Epoch.new!(source.start.seconds_since_j2000 - 1, :utc)}
      assert :fallback = SolarArray.solar_contacts(refinement, asset, session, clipped)
    end

    test "native states preserve J2 and every fixed-frame packed field across anchor and day boundaries" do
      alias Orbital.Astro.SphericalScene
      alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
      alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector}
      alias Orbital.MissionReference.J2Sampler
      alias Orbital.Reflector.Models.Illumination.Indexed
      alias Orbital.Astro.Trajectory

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
      source = Trajectory.prepare(scene, anchors, 30)
      assert %Trajectory{} = source
      refute Trajectory.prepare(scene, anchors, 29)
      [a, b | _] = anchors
      refute Trajectory.prepare(scene, [a, %{b | frame: Frame.earth_fixed()}], 30)
      refute Trajectory.prepare(scene, [a, %{b | epoch: %{b.epoch | scale: :tai}}], 30)
      refute Trajectory.prepare(%{scene | time_scale: :tai}, anchors, 30)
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

          assert Native.states(source, for(t <- chunk, into: <<>>, do: <<t::float-native>>)) ===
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
  end
end
