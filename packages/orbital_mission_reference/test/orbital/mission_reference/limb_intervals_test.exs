defmodule Orbital.MissionReference.LimbIntervalsTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.MissionReference.{ConstellationScaling, ReferenceMission}
  alias Orbital.Astro.SphericalScene
  alias Orbital.MissionReference.Attitude.Reference
  alias Orbital.{Reflector.Path.BeamIntervals, MissionAnalysis.Path.Clearance}

  test "an enclosure touching the body is uncertifiable" do
    assert Clearance.clearance_range({1, 0, 0}, {6500, 0, 0}, 122, 6378) == nil
  end

  test "every cap edge must clear the widest horizon despite rotation and spacecraft motion" do
    center = {7000, 0, 0}
    radius = 6378
    cap = 0.01
    horizon = :math.acos(radius / 7000)
    axis = fn angle -> {:math.cos(angle), :math.sin(angle), 0} end
    surface = Orbital.Astro.SurfaceCap.new(Orbital.Foundation.Ellipsoid.sphere(radius))
    grazing = %{axis: axis.(horizon + cap), angle: cap}
    near = %{axis: axis.(horizon + cap + 0.001), angle: cap}
    far = %{axis: axis.(:math.pi()), angle: cap}

    assert is_number(BeamIntervals.hidden_margin([far, near], center, 0, surface, 0))
    assert BeamIntervals.hidden_margin([far, grazing], center, 0, surface, 0) == nil
    assert BeamIntervals.hidden_margin([near], center, 0, surface, 0.002) == nil
    assert BeamIntervals.hidden_margin([near], center, 10, surface, 0) == nil
    assert BeamIntervals.hidden_margin([far], center, 622, surface, 0) == nil
    assert BeamIntervals.hidden_margin([], center, 0, surface, 0) == nil
  end

  test "an additional visible cap keeps exact first beam violations" do
    {mission, study} = Orbital.MissionReference.ShortArcFixture.inputs!()
    opts = [include_samples: false, refined_screen: true, limb_intervals: true]
    key = ["attitude_planning", "horizon_coverage", "assets", "demo-4", "terminal_path_evidence"]

    proofs = fn e ->
      Enum.filter(
        e["beam_interval_proofs"] || [],
        &(&1["method"] == "all_exclusion_regions_below_horizon")
      )
    end

    initial =
      Reference.run!(mission, study, Keyword.put(opts, :interval_checks, ["reflected_beam"]))

    assert proofs.(get_in(initial, key)) != []

    study =
      update_in(study, ["path_constraints", "assets", "demo-4", "rules"], fn rules ->
        Enum.map(rules, fn rule ->
          if rule["model"] == "reflected_beam" do
            update_in(
              rule,
              ["configuration", "exclusion_regions"],
              &(&1 ++
                  [
                    %{
                      "id" => "wide",
                      "latitude_deg" => 0,
                      "longitude_deg" => 0,
                      "radius_km" => 20_000
                    }
                  ])
            )
          else
            rule
          end
        end)
      end)

    exact = get_in(Reference.run!(mission, study, opts), key)

    optimized =
      get_in(
        Reference.run!(mission, study, Keyword.put(opts, :interval_checks, ["reflected_beam"])),
        key
      )

    assert proofs.(optimized) == []
    assert exact["status"] == "violated"

    for {level, original} <- Enum.zip(optimized["levels"], exact["levels"]) do
      assert level["first_issue"] == original["first_issue"]

      assert Enum.any?(
               level["first_issue"]["rules"],
               &(&1["rule_id"] == "reflected_beam" and &1["status"] == "violated")
             )
    end
  end

  test "unknown optics and blocked terminal modes retain exact reflected-beam evidence" do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6)

    study =
      study
      |> update_in(["path_constraints", "assets", "demo-2", "rules"], fn rules ->
        Enum.map(rules, fn r ->
          if r["model"] == "reflected_beam",
            do: put_in(r, ["configuration", "back_face_behavior"], "unknown"),
            else: r
        end)
      end)
      |> put_in(
        ["path_constraints", "assets", "demo-3", "modes", "standby", "optical_behavior"],
        "blocked_by_assumption"
      )

    opts = [include_samples: false, refined_screen: true, limb_intervals: true]
    exact = Reference.run!(mission, study, opts)

    proved =
      Reference.run!(mission, study, Keyword.put(opts, :interval_checks, ["reflected_beam"]))

    for id <- ~w(demo-2 demo-3) do
      key = ["attitude_planning", "horizon_coverage", "assets", id, "terminal_path_evidence"]
      evidence = get_in(proved, key)
      refute Map.has_key?(evidence, "beam_interval_proofs")
      assert evidence == get_in(exact, key)
    end
  end

  test "a hold with passing block endpoints and an interior violation retains every first issue" do
    {mission, study} = Orbital.MissionReference.ShortArcFixture.inputs!()
    p = ReferenceMission.prepare!(%{mission | "sample_step_s" => 1, "max_step_s" => 1})
    asset = Enum.find(p.assets, &(&1.id == "demo-2"))
    states = asset.trajectory.states
    mid = Enum.at(states, 120).position_km
    axis = V.scale(mid, -1 / V.norm(mid))
    radius = p.context.body.equatorial_radius_km

    clearance = fn i ->
      r = Enum.at(states, i).position_km
      nadir = V.scale(r, -1 / V.norm(r))

      SphericalScene.degrees(
        :math.atan2(V.norm(V.cross(axis, nadir)), V.dot(axis, nadir)) -
          :math.asin(radius / V.norm(r))
      )
    end

    low = clearance.(120) + 0.10
    assert clearance.(112) > low and clearance.(128) > low

    [rule] =
      Enum.filter(
        study["path_constraints"]["assets"]["demo-2"]["rules"],
        &(&1["id"] == "limb_axis")
      )

    rule =
      rule
      |> put_in(["configuration", "body_axis"], Tuple.to_list(axis))
      |> put_in(["configuration", "minimum_angle_deg"], low)

    # This independently certified rule must regain its exact angle and margins
    # on the first sample where the grazing rule fails.
    wide =
      rule |> Map.put("id", "wide_limb") |> put_in(["configuration", "minimum_angle_deg"], -180)

    beam =
      Enum.find(
        study["path_constraints"]["assets"]["demo-2"]["rules"],
        &(&1["model"] == "reflected_beam")
      )

    study = put_in(study, ["path_constraints", "assets", "demo-2", "rules"], [wide, rule, beam])

    opts = [
      refined_screen: true,
      include_samples: false,
      service_unavailable_asset_ids: ["demo-2"]
    ]

    exact = Reference.run!(mission, study, opts)

    compact =
      Reference.run!(
        mission,
        study,
        Keyword.merge(opts, limb_intervals: true, interval_checks: ["reflected_beam"])
      )

    for key <-
          ~w(opportunities activities selection_decisions remaining_resource_budgets requests),
        do: assert(exact[key] == compact[key])

    a = exact["attitude_planning"]
    b = compact["attitude_planning"]
    assert a["resource_feasibility"] == b["resource_feasibility"]
    assert a["transitions"] == b["transitions"]

    assert b["path_constraints"]["rule_evaluation_count"] <
             a["path_constraints"]["rule_evaluation_count"]

    assets = a["horizon_coverage"]["assets"]

    for {id, optimized} <- b["horizon_coverage"]["assets"] do
      original = assets[id]

      assert Map.delete(original, "terminal_path_evidence") ==
               Map.delete(optimized, "terminal_path_evidence")

      e = optimized["terminal_path_evidence"]
      baseline = original["terminal_path_evidence"]

      assert Map.drop(e, ["levels", "limb_interval_proofs", "beam_interval_proofs"]) ==
               Map.delete(baseline, "levels")

      for {level, orig} <- Enum.zip(e["levels"], baseline["levels"]) do
        assert Map.delete(level, "samples") == Map.delete(orig, "samples")

        for {sample, ref} <- Enum.zip(level["samples"], orig["samples"]) do
          assert Map.delete(sample, "rules") == Map.delete(ref, "rules")

          for {row, old} <- Enum.zip(sample["rules"], ref["rules"]) do
            cond do
              i = row["interval_proof_index"] ->
                proof = Enum.fetch!(e["limb_interval_proofs"], i)
                assert proof["rule_id"] == old["rule_id"] and old["status"] == "supported"

                assert sample["epoch_s"] >= proof["starts_at_s"] and
                         sample["epoch_s"] <= proof["ends_at_s"]

                angle = old["metrics"]["angle_deg"]

                assert angle >= proof["lower_clearance_deg"] and
                         angle <= proof["upper_clearance_deg"]

              i = row["beam_interval_proof_index"] ->
                proof = Enum.fetch!(e["beam_interval_proofs"], i)
                assert proof["rule_id"] == old["rule_id"] and old["status"] == "supported"

                assert sample["epoch_s"] >= proof["starts_at_s"] and
                         sample["epoch_s"] <= proof["ends_at_s"]

                case proof["method"] do
                  "fixed_hold_reflected_cone_misses_body" ->
                    assert proof["min_axis_limb_clearance_deg"] > proof["cone_half_angle_deg"]
                    assert old["metrics"]["cone_misses_body"] == true

                  "all_exclusion_regions_below_horizon" ->
                    assert proof["min_region_horizon_clearance_deg"] > 0
                    assert proof["region_count"] > 0

                    assert Enum.all?(
                             old["checks"],
                             &(&1["reason"] in [
                                 "region_not_visible",
                                 "cone_misses_body",
                                 "solar_disk_fully_occulted",
                                 "non_reflecting_back_face_by_assumption"
                               ])
                           )
                end

              true ->
                assert row == old
            end
          end
        end
      end
    end

    demo = b["horizon_coverage"]["assets"]["demo-2"]["terminal_path_evidence"]
    assert [_ | _] = demo["beam_interval_proofs"]

    assert Enum.any?(hd(demo["levels"])["samples"], fn row ->
             Enum.any?(row["rules"], &Map.has_key?(&1, "beam_interval_proof_index"))
           end)

    start = Orbital.Foundation.Epoch.to_seconds(hd(states).epoch)

    for level <- assets["demo-2"]["terminal_path_evidence"]["levels"] do
      assert level["first_issue"]["epoch_s"] > start + 112
      assert level["first_issue"]["epoch_s"] <= start + 120
      assert level["first_issue"]["status"] == "violated"
    end
  end

  test "the compact reference planner binds a supplied lunar source to the rule" do
    {mission, study} = Orbital.MissionReference.ShortArcFixture.inputs!()
    t = mission["epoch_s"]
    moon = Orbital.MissionReference.LunarFixture.handle(t, t + mission["duration_s"])

    rule = %{
      "id" => "moon_axis",
      "model" => "angular",
      "configuration" => %{
        "body_axis" => [1, 0, 0],
        "reference" => %{"kind" => "moon_limb"},
        "minimum_angle_deg" => 10,
        "maximum_angle_deg" => 180
      }
    }

    study = update_in(study, ["path_constraints", "assets", "demo-4", "rules"], &(&1 ++ [rule]))

    report =
      Reference.run!(mission, study,
        moon: moon,
        include_samples: false,
        refined_screen: true,
        limb_intervals: true,
        moving_limb: true
      )

    captured = report["attitude_planning"]["path_constraints"]["captured_rules"]

    assert Enum.any?(captured, fn r ->
             get_in(r, ["assumptions", "moon", "source", "prepared_sha256"]) == moon.identity
           end)
  end
end
