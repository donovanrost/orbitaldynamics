defmodule Orbital.MissionReference.RefinedScreenTest do
  use ExUnit.Case, async: true, group: Orbital.MissionReference.FleetReplay.discovery_group()
  alias Orbital.Foundation.Vector3

  alias Orbital.MissionReference.{
    ReferenceMission,
    ReferenceResolution.RefinedScreen,
    ConstellationScaling
  }

  alias Orbital.Astro.SphericalScene

  alias Orbital.MissionReference.Attitude.Reference

  defp unit(v), do: Vector3.scale(v, 1 / Vector3.norm(v))

  defp cross_track_target(up, request, start) do
    {x, y, z} = up

    target = %{
      request.subject
      | latitude_deg: :math.asin(z) * 180 / :math.pi(),
        longitude_deg: :math.atan2(y, x) * 180 / :math.pi()
    }

    %{request | subject: target, starts_at_s: start, ends_at_s: start + 30}
  end

  test "indexed block candidates match a full site scan across the antimeridian and poles" do
    alias Orbital.MissionAnalysis.Discovery.SiteIndex

    sites =
      for lat <- [-90, -30, 0, 30, 90],
          lon <- [-180, -179, 0, 179, 180],
          h <- [-0.5, 0, 9],
          do: %{subject: %{latitude_deg: lat, longitude_deg: lon, altitude_km: h}}

    blocks = [
      {0, 16, {-6900, 0, 0}, 20},
      {16, 32, {-6880, 10, 10}, 30},
      {32, 48, {0, 0, 6900}, 10},
      {48, 64, {-6900, 0, 0}, 20},
      {64, 80, {0, 0, 6360}, 0}
    ]

    index = SiteIndex.new(sites)
    spans = SiteIndex.intervals(index, blocks)

    for %{subject: target} <- sites, {a, b, center, reach} <- blocks do
      phi = SphericalScene.radians(target.latitude_deg)
      lon = SphericalScene.radians(target.longitude_deg)
      up = {:math.cos(phi) * :math.cos(lon), :math.cos(phi) * :math.sin(lon), :math.sin(phi)}

      included =
        Enum.any?(
          Map.get(spans, SiteIndex.key(target), []),
          fn {first, last} -> first <= a and b <= last end
        )

      origin =
        Orbital.Foundation.Ellipsoid.to_cartesian(
          Orbital.Foundation.Ellipsoid.wgs84(),
          target.latitude_deg,
          target.longitude_deg,
          target.altitude_km
        )

      assert included == Vector3.dot(Vector3.subtract(center, origin), up) + reach >= 0
    end

    assert spans[{0.0, 180.0, 0.0}] == [{0, 32}, {48, 64}]
    assert SiteIndex.intervals(index, [{64, 80, :unknown, 0} | blocks]) == %{}
  end

  test "co-located tangent planes separate low and high passes in both screens" do
    alias Orbital.Foundation.{CentralBody, SurfaceSite}
    alias Orbital.MissionAnalysis.SampledScreen
    alias Orbital.MissionAnalysis.Discovery.SiteIndex
    alias Orbital.Imager.Models.Imaging

    body = CentralBody.earth()

    requests =
      for h <- [-0.5, 0, 9] do
        %{
          subject: SurfaceSite.new!(:site, 0, 0, altitude_km: h),
          model: Imaging,
          segment: nil,
          starts_at_s: 0,
          ends_at_s: 10,
          duration_s: 10
        }
      end

    duplicate = %{subject: %{latitude_deg: -0.0, longitude_deg: 0, altitude_km: -0.0}}
    index = SiteIndex.new([duplicate | requests])
    assert {sites, _} = index
    assert length(sites) == 3

    for clearance <- [-0.25, 4.5] do
      point = {body.equatorial_radius_km + clearance, 2500.0, 0.0}
      spans = SiteIndex.intervals(index, [{0, 10, point, 0}])
      rows = for t <- [0, 10], do: {t, point, Vector3.norm(point) * 1.0e-10}

      for q <- requests do
        site = SphericalScene.site_constants(%{body: body}, q.subject)
        {:ok, direct} = SphericalScene.geometry(point, {0.0, 1.0, 0.0}, site)
        visible = direct.elevation_deg > 0
        assert visible == clearance > q.subject.altitude_km
        assert visible == (spans[SiteIndex.key(q.subject)] == [{0, 10}])
        assert visible == is_nil(SampledScreen.reject({body, rows}, q, 10))
      end
    end
  end

  test "packed and time-bucketed illumination rows retain separate co-located origins" do
    alias Orbital.Reflector.Models.Illumination.Discovery.NativeIntervals
    alias Orbital.MissionAnalysis.Discovery.SiteIndex
    alias Orbital.Reflector.Models.Illumination

    {mission, _} = ConstellationScaling.fleet_inputs!("illumination", 1, 1)
    %{assets: [asset], requests: [base], context: scene} = ReferenceMission.prepare!(mission)
    payload = asset.capabilities[Illumination]

    requests =
      for h <- [-0.5, 0, 9] do
        %{base | id: "request-#{h}", subject: %{base.subject | altitude_km: h}}
      end

    assert {:packed, keys, _, sites} = NativeIntervals.index(requests, payload, scene, 30, 1)
    assert map_size(sites) == 3
    assert MapSet.new(Map.keys(sites)) == SiteIndex.keys(requests)

    for {q, {key, id, packed}} <- Enum.zip(requests, Tuple.to_list(keys)) do
      assert key == SiteIndex.key(q.subject)
      assert id == q.id
      {:ok, session, _} = Illumination.prepare(q, payload, scene)
      assert packed == NativeIntervals.pack_site(session)
    end

    buckets = NativeIntervals.index(requests, payload, scene, 10, 1)
    assert map_size(buckets) > 0
    for {_, {_, local}} <- buckets, do: assert(local == sites)
  end

  test "a grazing pass between two below-horizon anchors survives" do
    base = ReferenceMission.load!("priv/studies/reference_illumination.json")

    p =
      ReferenceMission.prepare!(%{
        base
        | "duration_s" => 30,
          "sample_step_s" => 30,
          "max_step_s" => 30
      })

    [asset] = p.assets
    [request] = p.requests
    {sample, screen} = RefinedScreen.build!(p.assets, 30, p.context)
    t = Orbital.Foundation.Epoch.to_seconds(hd(asset.trajectory.states).epoch)

    [a, m, b] =
      for dt <- [0, 15, 30] do
        {:ok, state} = sample.(asset, t + dt)
        {:ok, env} = SphericalScene.environment_at(p.context, state)
        SphericalScene.fixed(env, state.position_km)
      end

    tangent = unit(Vector3.subtract(b, a))
    radial = Vector3.subtract(m, Vector3.scale(tangent, Vector3.dot(m, tangent)))
    radius = p.context.body.equatorial_radius_km
    fraction = (radius + 0.05) / Vector3.norm(radial)
    side = unit(Vector3.cross(tangent, radial))

    up =
      Vector3.add(
        Vector3.scale(unit(radial), fraction),
        Vector3.scale(side, :math.sqrt(1 - fraction * fraction))
      )

    assert Vector3.dot(a, up) < radius and Vector3.dot(b, up) < radius
    assert Vector3.dot(m, up) > radius
    graze = cross_track_target(up, request, t)
    session = %{scene: p.context}
    assert RefinedScreen.exclusion(screen, sample, asset, session, graze) == nil
    far = cross_track_target(Vector3.scale(up, -1), request, t)

    {indexed_sampler, indexed_screen, _, _} =
      RefinedScreen.projectable!([asset], 30, p.context, false, [graze, far])

    indexed = %{screening_state: indexed_screen, state_at: indexed_sampler}
    assert RefinedScreen.candidate_intervals(indexed, asset, session, graze) == [{t, t + 30}]

    assert RefinedScreen.candidate_intervals(
             %{indexed | state_at: fn a, t -> sample.(a, t) end},
             asset,
             session,
             graze
           ) == nil

    assert RefinedScreen.candidate_intervals(
             indexed,
             asset,
             %{scene: %{p.context | time_scale: :tai}},
             graze
           ) == nil

    admission = Map.put(indexed, :minimum_sample_count, 31)
    assert RefinedScreen.indexed_samples(admission, asset, graze, p.context, 1, 31) == 31

    assert RefinedScreen.indexed_samples(
             admission,
             asset,
             %{graze | segment: %{}},
             p.context,
             1,
             31
           ) == 31

    assert RefinedScreen.indexed_samples(
             admission,
             asset,
             graze,
             %{p.context | time_scale: :tai},
             1,
             31
           ) == 31

    policy = %{screening_state: screen, state_at: sample}
    assert RefinedScreen.within_budget?([asset], [far], p.context, policy, 0)
    refute RefinedScreen.within_budget?([asset], [graze], p.context, policy, 0)

    assert RefinedScreen.exclusion(screen, sample, asset, session, far)[
             "upper_horizon_numerator_km"
           ] < 0

    assert RefinedScreen.exclusion(screen, fn a, t -> sample.(a, t) end, asset, session, far) ==
             nil

    assert RefinedScreen.exclusion(
             screen,
             sample,
             asset,
             %{scene: %{p.context | time_scale: :tai}},
             far
           ) == nil
  end

  test "uncertified RK4 stages fall back and cannot reduce the work charged at admission" do
    base = ReferenceMission.load!("priv/studies/reference_illumination.json")

    p =
      ReferenceMission.prepare!(%{
        base
        | "duration_s" => 30,
          "sample_step_s" => 30,
          "max_step_s" => 30
      })

    [asset] = p.assets
    [a, b] = asset.trajectory.states
    fast = %{a | velocity_km_s: {10000, 0, 0}}
    asset = %{asset | trajectory: %{asset.trajectory | states: [fast, b]}}
    {sample, screen} = RefinedScreen.build!([asset], 30, p.context)
    [request] = p.requests

    request = %{
      request
      | starts_at_s: Orbital.Foundation.Epoch.to_seconds(a.epoch),
        ends_at_s: Orbital.Foundation.Epoch.to_seconds(b.epoch)
    }

    assert RefinedScreen.exclusion(screen, sample, asset, %{scene: p.context}, request) == nil
    policy = %{screening_state: screen, state_at: sample}
    refute RefinedScreen.within_budget?([asset], [request], p.context, policy, 1)
    assert RefinedScreen.within_budget?([asset], [request], p.context, policy, 2)
  end

  test "each shard samples only its own spacecraft from the original off-grid anchors" do
    {mission, _study} = ConstellationScaling.fleet_inputs!("illumination", 6)

    for screened? <- [false, true] do
      {:ok, p} =
        Orbital.MissionReference.ReferenceResolution.prepare(
          mission,
          %{"sample_step_s" => 7, "max_step_s" => 2},
          [tracking_lookback_s: 1, time_tolerance_s: 0.1, max_extra_evaluations: 32],
          screened?
        )

      [asset, other | _] = p.assets
      policy = p.options[:window_refinement]

      factory =
        policy.discovery_shard.(policy.state_at, policy.screening_state, p.context, [asset.id])

      {sampler, _screen} = factory.()
      epoch = Orbital.Foundation.Epoch.to_seconds(hd(asset.trajectory.states).epoch) + 4.5
      assert sampler.(asset, epoch) == policy.state_at.(asset, epoch)
      assert_raise KeyError, fn -> sampler.(other, epoch) end
    end
  end

  test "horizon projection requires the original sampler, scene and limb lookup" do
    {mission, _} = ConstellationScaling.fleet_inputs!("illumination", 2)

    {:ok, p} =
      Orbital.MissionReference.ReferenceResolution.prepare(
        mission,
        %{"sample_step_s" => 7, "max_step_s" => 2},
        [tracking_lookback_s: 1, time_tolerance_s: 0.1, max_extra_evaluations: 32],
        true,
        true
      )

    policy = p.options[:window_refinement]
    [asset | _] = p.assets
    project = RefinedScreen.horizon_projector(policy, p.context)
    shard = project.(asset.id).()
    assert is_nil(shard.screening_state)
    query = {:standby_cells, asset.id}
    expected = policy.path_state.(policy.state_at, p.context, query)
    assert {_, [_ | _]} = expected
    assert shard.path_state.(shard.state_at, p.context, query) === expected

    changed = %{policy | path_state: fn _, _, _ -> [] end}
    refute RefinedScreen.horizon_projector(changed, p.context)
    changed = %{policy | state_at: fn a, t -> policy.state_at.(a, t) end}
    refute RefinedScreen.horizon_projector(changed, p.context)
    refute RefinedScreen.horizon_projector(policy, %{p.context | time_scale: :tai})
  end

  test "a discovery shard cannot silently replace a caller's changed sampler" do
    mission = ReferenceMission.load!("priv/studies/reference_illumination.json")

    {:ok, p} =
      Orbital.MissionReference.ReferenceResolution.prepare(
        mission,
        %{"sample_step_s" => 10, "max_step_s" => 5},
        [tracking_lookback_s: 1, time_tolerance_s: 0.1, max_extra_evaluations: 32],
        true
      )

    opts =
      p.options
      |> Keyword.update!(:window_refinement, fn r ->
        %{r | state_at: fn asset, t -> r.state_at.(asset, t) end}
      end)
      |> Keyword.put(:discovery_workers, 2)

    assert {:error, {:invalid_mission_analysis, "reference discovery sampler or scene changed"}} =
             Orbital.MissionAnalysis.run(p.assets, p.requests, p.context, opts)
  end

  test "local discovery shards preserve the complete refined report across different anchor and output meshes" do
    {mission, study} = ConstellationScaling.clustered_inputs!(33)
    study = put_in(study, ["resolution_level", "sample_step_s"], 5)

    opts = [
      include_samples: false,
      refined_screen: true,
      limb_intervals: true,
      interval_checks: ["reflected_beam"],
      idle_battery_bounds: true,
      service_unavailable_asset_ids: ["demo-17"]
    ]

    exact = Reference.run!(mission, study, opts)
    assert exact["activities"] != []
    assert Reference.run!(mission, study, Keyword.put(opts, :discovery_workers, 3)) == exact
  end

  test "final Sun reuse preserves all physical samples, including different angle limits" do
    {m, s} = ConstellationScaling.fleet_inputs!("illumination", 6)

    # The two idle assets need a real sampled failure to exercise cross-asset
    # result sharing when supported transition samples can use phase proofs.
    s =
      Enum.reduce([{"demo-2", 110}, {"demo-3", 180}, {"demo-5", 180}], s, fn {id, limit}, study ->
        update_in(study, ["path_constraints", "assets", id, "rules"], fn rules ->
          Enum.map(rules, fn
            %{"id" => "sun_axis"} = rule ->
              put_in(rule, ["configuration", "minimum_angle_deg"], limit)

            rule ->
              rule
          end)
        end)
      end)

    opts = [include_samples: false, refined_screen: true]
    original = Reference.run!(m, s, opts)
    changed = put_in(s, ["path_constraints", "reuse_sun_checks"], true)
    reused = Reference.run!(m, changed, opts)

    for k <- ~w(requests activities opportunities selection_decisions remaining_resource_budgets),
        do: assert(original[k] == reused[k])

    before = original["attitude_planning"]
    after_reuse = reused["attitude_planning"]
    assert Map.delete(before, "path_constraints") == Map.delete(after_reuse, "path_constraints")

    assert before["path_constraints"]["captured_rules"] ==
             after_reuse["path_constraints"]["captured_rules"]

    # Both idle assets encounter the same Sun rule at the initial epoch.
    [a, b] =
      for id <- ["demo-3", "demo-5"] do
        evidence = after_reuse["horizon_coverage"]["assets"][id]["terminal_path_evidence"]
        sample = hd(hd(evidence["levels"])["samples"])
        Enum.find(sample["rules"], &(&1["rule_id"] == "sun_axis"))
      end

    assert is_map(a) and :erts_debug.same(a, b)

    budget = after_reuse["path_constraints"]["rule_evaluation_count"]
    assert budget < before["path_constraints"]["rule_evaluation_count"]

    assert {:error, :path_evaluation_budget_exhausted} =
             Reference.run_profiled(
               m,
               put_in(s, ["path_constraints", "max_evaluations"], budget),
               opts
             )

    assert {:ok, _, _} =
             Reference.run_profiled(
               m,
               put_in(changed, ["path_constraints", "max_evaluations"], budget),
               opts
             )
  end

  test "exhaustive and screened refined windows, decisions and complete physical replay agree" do
    {m, s} = Orbital.MissionReference.ShortArcFixture.inputs!()
    first = Reference.run!(m, s, include_samples: false)
    second = Reference.run!(m, s, include_samples: false, refined_screen: true)

    for k <-
          ~w(opportunities activities selection_decisions remaining_resource_budgets attitude_planning),
        do: assert(first[k] == second[k])

    for seconds <- [15, 30] do
      coarse =
        Reference.run!(m, s, include_samples: false, refined_screen: true, coarse_scan_s: seconds)

      for key <- ~w(opportunities activities attitude_planning),
          do: assert(first[key] == coarse[key])
    end

    assert first["opportunities"] != []

    assert Enum.any?(second["analyses"], fn row ->
             get_in(row, ["opportunity_evidence", "event_search", "searched_scan_intervals"])
           end)

    assert Enum.any?(
             second["analyses"],
             &get_in(&1, ["opportunity_evidence", "refined_visibility_bound"])
           )

    for {a, b} <- Enum.zip(first["analyses"], second["analyses"]) do
      cond do
        get_in(b, ["opportunity_evidence", "refined_visibility_bound"]) ->
          assert a["opportunities"] == [] and b["opportunities"] == []

        get_in(b, ["opportunity_evidence", "event_search", "searched_scan_intervals"]) ->
          assert a["opportunities"] == b["opportunities"]

          assert a["opportunity_evidence"]["total_evaluation_count"] >
                   b["opportunity_evidence"]["total_evaluation_count"]

        true ->
          assert a == b
      end
    end
  end
end
