defmodule Orbital.MissionReference.Path.ReferenceTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.MissionReference.Attitude.Reference

  test "reference example rejects a kinematically eligible request with path evidence and rechecks final transitions" do
    study =
      ReferenceMission.load!("priv/studies/illumination_path.json")
      |> put_in(["path_constraints", "sample_steps_s"], [5, 1])

    mission =
      ReferenceMission.load!("priv/studies/reference_attitude.json") |> Map.put("duration_s", 250)

    report = Reference.run!(mission, study)
    assert length(report["activities"]) == 1
    [a] = report["activities"]
    assert a["path_evidence"]["status"] == "supported"

    assert Enum.all?(
             report["attitude_planning"]["transitions"],
             &(&1["path_evidence"]["status"] == "supported")
           )

    verify_phase_bounds(report, mission, study)

    rejected = Enum.find(report["requests"], &(&1["request_id"] == "illumination-primary"))
    assert rejected["opportunity_count"] > 0
    assert rejected["status"] == "unfulfilled"

    decision =
      Enum.find(report["selection_decisions"], &(&1["request_id"] == "illumination-primary"))

    assert Enum.any?(decision["attitude_assessment"]["attempts"], fn a ->
             a["path_checks"] |> Map.values() |> Enum.any?(&(&1["status"] == "violated"))
           end)

    assert report == report |> :json.encode() |> IO.iodata_to_binary() |> :json.decode()
    captured = report["attitude_planning"]["path_constraints"]["captured_rules"]
    assert Enum.any?(captured, &(&1["rule_id"] == "reflected_beam"))
  end

  defp verify_phase_bounds(report, mission, study) do
    alias Orbital.MissionAnalysis.Motion
    alias Orbital.MissionAnalysis.Path.Checks.Angular
    alias Orbital.Foundation.{CentralBody, Pointing}
    alias Orbital.MissionReference.AnchorSampler

    step = study["resolution_level"]["sample_step_s"]
    prepared = ReferenceMission.prepare!(Map.merge(mission, study["resolution_level"]))
    sampler = AnchorSampler.new!(prepared.assets, CentralBody.earth(), step)

    for plan <- report["attitude_planning"]["transitions"] do
      asset = Enum.find(prepared.assets, &(&1.id == plan["asset_id"]))
      rules = study["path_constraints"]["assets"][asset.id]["rules"]
      origin = plan["source_epoch_s"]

      for row <- plan["path_evidence"]["angular_phase_checks"], row["bounds"] do
        phase =
          Enum.find(
            plan["phases"],
            &(&1["kind"] == row["phase"] and &1["starts_after_s"] == row["starts_after_s"])
          )

        rule = Enum.find(rules, &(&1["id"] == row["rule_id"]))
        {:ok, session, _} = Angular.prepare(asset, prepared.context, rule["configuration"])

        for i <- 0..512 do
          t =
            origin + phase["starts_after_s"] +
              (phase["ends_after_s"] - phase["starts_after_s"]) * i / 512

          {:ok, state} = sampler.(asset, t)
          q = Motion.kinematics_at_phase(phase, origin, t).quaternion
          {:ok, measured} = Angular.evaluate(state, Pointing.new!(state.frame, q), %{}, session)
          angle = measured.metrics["angle_deg"]

          assert angle >= row["bounds"]["lower_angle_deg"] and
                   angle <= row["bounds"]["upper_angle_deg"]
        end
      end
    end
  end

  test "a reflected-beam rule with no exclusion regions states that nothing is kept out" do
    study =
      ReferenceMission.load!("priv/studies/illumination_path.json")
      |> put_in(["path_constraints", "sample_steps_s"], [5, 1])
      |> update_in(["path_constraints", "assets", "demo-1", "rules"], fn rules ->
        Enum.map(rules, fn
          %{"id" => "reflected_beam"} = r -> put_in(r, ["configuration", "exclusion_regions"], [])
          r -> r
        end)
      end)

    mission =
      ReferenceMission.load!("priv/studies/reference_attitude.json") |> Map.put("duration_s", 250)

    report = Reference.run!(mission, study)
    [a] = report["activities"]
    assert a["path_evidence"]["status"] == "supported"
    assert report |> :json.encode() |> IO.iodata_to_binary() =~ "no_exclusion_regions_declared"
  end
end
