defmodule OrbitalDynamics.MissionAnalysis.LimbIntervalsTest do
  use ExUnit.Case, async: true
  alias OrbitalDynamics.Vector3, as: V
  alias OrbitalDynamics.MissionAnalysis.{ConstellationScaling, ReferenceMission}
  alias OrbitalDynamics.SphericalScene
  alias OrbitalDynamics.MissionAnalysis.Attitude.Reference
  alias OrbitalDynamics.MissionAnalysis.Path.LimbIntervals

  test "an enclosure touching the body is uncertifiable" do
    assert LimbIntervals.clearance_range({1, 0, 0}, {6500, 0, 0}, 122, 6378) == nil
  end

  test "unknown optics and blocked terminal modes retain exact reflected-beam evidence" do
    {mission, study} = ConstellationScaling.distinct_inputs!(6)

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
    proved = Reference.run!(mission, study, Keyword.put(opts, :beam_intervals, true))

    for id <- ~w(demo-2 demo-3) do
      key = ["attitude_planning", "horizon_coverage", "assets", id, "terminal_path_evidence"]
      evidence = get_in(proved, key)
      refute Map.has_key?(evidence, "beam_interval_proofs")
      assert evidence == get_in(exact, key)
    end
  end

  test "a hold with passing block endpoints and an interior violation retains every first issue" do
    {mission, study} = ConstellationScaling.distinct_inputs!(6)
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
        Keyword.merge(opts, limb_intervals: true, beam_intervals: true)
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
                assert proof["min_axis_limb_clearance_deg"] > proof["cone_half_angle_deg"]

                assert sample["epoch_s"] >= proof["starts_at_s"] and
                         sample["epoch_s"] <= proof["ends_at_s"]

                assert old["metrics"]["cone_misses_body"] == true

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

    start = hd(states).epoch.seconds_since_j2000

    for level <- assets["demo-2"]["terminal_path_evidence"]["levels"] do
      assert level["first_issue"]["epoch_s"] > start + 112
      assert level["first_issue"]["epoch_s"] <= start + 120
      assert level["first_issue"]["status"] == "violated"
    end
  end
end
