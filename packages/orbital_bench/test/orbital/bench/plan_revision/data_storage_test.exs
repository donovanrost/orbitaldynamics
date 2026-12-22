defmodule Orbital.Bench.PlanRevision.DataStorageTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.{ReferenceMission, Design}
  alias Orbital.MissionReference.Attitude.Reference, as: Planner

  alias Orbital.MissionReference.PlanRevision.{
    Reference,
    Prediction,
    Advance,
    ExecutionCheckpoint
  }

  alias Orbital.MissionVerification.PlanValidation.Checker
  alias Orbital.MissionReference.IndependentPlanFixture, as: Fixture
  alias Orbital.Components.Catalog

  setup_all do
    load = fn file ->
      Application.app_dir(:orbital_mission_reference, "priv/studies/" <> file)
      |> ReferenceMission.load!()
    end

    mission = load.("reference_energy.json")

    study =
      update_in(
        load.("illumination_recorder.json"),
        ["resources", "assets", "demo-1"],
        &Enum.filter(&1, fn m -> m["model"] == "data_storage" end)
      )

    %{mission: mission, study: study, root: Reference.create!(mission, study)}
  end

  test "independent replay checks required activity playback", c do
    study =
      put_in(
        c.study,
        ["path_constraints", "assets", "demo-1", "modes", "reflecting", "delivery_rate_bit_s"],
        500_000
      )

    root = Reference.create!(c.mission, study)
    assert Checker.snapshot(root)["status"] == "passed"

    path = [
      "payload",
      "report",
      "attitude_planning",
      "resource_feasibility",
      "assets",
      "demo-1",
      "models",
      Access.at(0),
      "levels",
      Access.at(0),
      "final_state",
      "delivered_bit"
    ]

    assert get_in(root, path) > 0
    corrupted = put_in(root, path, 0) |> Fixture.rehash()
    assert Enum.any?(Checker.snapshot(corrupted)["issues"], &(&1["code"] == "storage_timeline"))
  end

  test "replay, lossless service and contact attribution at each cadence", c do
    report = c.root["payload"]["report"]
    assert Checker.snapshot(c.root)["status"] == "passed"
    [model] = report["attitude_planning"]["resource_feasibility"]["assets"]["demo-1"]["models"]

    for level <- model["levels"] do
      final = level["final_state"]
      assert final["generated_bit"] > 0
      assert final["stored_bit"] == 0
      assert final["downlinked_bit"] == final["generated_bit"] + 1_000_000
      assert Enum.any?(level["samples"], &(&1["starts_at_s"] == 820_497_810.5))
    end

    for changes <- [
          ["levels", Access.at(0), "final_state", "stored_bit"],
          ["levels", Access.at(0), "samples", Access.at(-1), "metrics", "overflow_bit"],
          ["levels", Access.at(0), "samples", Access.at(-1), "metrics", "contact_id"]
        ] do
      path =
        [
          "payload",
          "report",
          "attitude_planning",
          "resource_feasibility",
          "assets",
          "demo-1",
          "models",
          Access.at(0)
        ] ++ changes

      corrupted = put_in(c.root, path, 123) |> Fixture.rehash()
      assert Enum.any?(Checker.snapshot(corrupted)["issues"], &(&1["code"] == "storage_timeline"))
    end
  end

  test "independent verifier reports an idle storage certificate without inventing a handoff",
       c do
    path = [
      "payload",
      "report",
      "attitude_planning",
      "resource_feasibility",
      "assets",
      "demo-1",
      "models",
      Access.at(0)
    ]

    compact =
      update_in(
        c.root,
        path,
        &Map.merge(&1, %{
          "levels" => [],
          "resolution_status" => "certified_by_storage_bound",
          "reserve_certificate" => %{"method" => "zero_downlink_idle_storage_bound"}
        })
      )
      |> Fixture.rehash()

    result = Checker.snapshot(compact)

    assert Enum.any?(
             result["issues"],
             &(&1["code"] == "storage_certificate_unsupported" and &1["severity"] == "unsupported")
           )

    refute result["expected_storage"]
  end

  test "capacity alone removes service and study operations are separate from catalog hardware",
       c do
    p = ["resources", "assets", "demo-1", Access.at(0), "configuration", "capacity_bit"]

    mission =
      c.mission
      |> put_in(["requests", Access.at(1), "starts_at_s"], 820_497_661)
      |> put_in(["requests", Access.at(1), "ends_at_s"], 820_497_681)

    assert Planner.run!(mission, c.study)["activities"] != []
    rejected = Planner.run!(mission, put_in(c.study, p, 1_000_001))
    assert rejected["activities"] == []
    assert c.root["payload"]["report"]["activities"] != []

    design =
      Application.app_dir(:orbital_components, "priv/examples/recorder_spacecraft_design.json")
      |> File.read!()
      |> Catalog.decode!()

    snapshot = Catalog.snapshot!()

    conditions =
      Application.app_dir(
        :orbital_components,
        "priv/examples/recorder_spacecraft_conditions.json"
      )
      |> File.read!()
      |> Catalog.decode!()

    source = %{"transcription" => "assumed", "basis" => "Recorder study inputs"}
    operations = c.study["data_storage_operations"]["demo-1"]

    conditions =
      conditions
      |> put_in(["initial_state", "initial_bit"], %{
        "value" => operations["initial_bit"],
        "unit" => "bit",
        "source" => source
      })
      |> put_in(["loads", "downlink_contacts"], %{
        "value" => operations["downlink_contacts"],
        "source" => source
      })

    compiled =
      c.study
      |> put_in(["resources", "assets"], %{})
      |> Map.put("spacecraft_designs", %{"demo-1" => design})
      |> Map.put("operating_conditions", %{"demo-1" => conditions})
      |> Map.delete("data_storage_operations")

    designed = update_in(c.mission, ["assets", Access.at(0)], &Map.delete(&1, "dry_mass_kg"))
    report = Planner.run!(designed, compiled, catalog_snapshot: snapshot)

    assert report["attitude_planning"]["resource_feasibility"] ==
             c.root["payload"]["report"]["attitude_planning"]["resource_feasibility"]

    assert {:error, [_ | _]} =
             Design.compile(put_in(design, ["instances", Access.at(0), "quantity"], 2), snapshot)

    duplicate =
      put_in(
        c.study,
        ["resources", "assets", "demo-1", Access.at(0), "configuration", "initial_bit"],
        5
      )

    assert_raise ArgumentError, ~r/overlaps/, fn -> Planner.run!(c.mission, duplicate) end
  end

  test "checkpoint carries the recorder before playback and rejects missing state", c do
    activity = List.last(c.root["payload"]["report"]["activities"])
    update = Prediction.update!(c.root, activity["ends_at_s"])
    stored = update["assets"]["demo-1"]["data_storage_bit"]["recorder"]
    assert stored > 1_000_000
    missing = update_in(update, ["assets", "demo-1"], &Map.delete(&1, "data_storage_bit"))
    assert_raise ArgumentError, fn -> Advance.accept!(c.root, missing) end

    cp =
      Advance.accept!(c.root, update).execution_checkpoint
      |> :json.encode()
      |> IO.iodata_to_binary()
      |> :json.decode()

    assert ExecutionCheckpoint.verify!(cp, c.root) == cp

    assert {[], _} =
             Orbital.MissionVerification.PlanValidation.ExecutionCheckpoint.check(
               cp,
               c.root,
               update,
               "checkpoint"
             )

    child = Advance.plan!(c.root, cp, %{}).revised_snapshot
    [row] = child["payload"]["inputs"]["study"]["resources"]["assets"]["demo-1"]
    assert row["configuration"]["initial_bit"] == stored
    assert Checker.snapshot(child)["status"] == "passed"

    # A persisted study can keep the equivalent operating input in its overlay.
    equivalent =
      child
      |> update_in(["payload", "inputs", "study"], fn study ->
        study
        |> update_in(
          ["resources", "assets", "demo-1", Access.at(0), "configuration"],
          &Map.delete(&1, "initial_bit")
        )
        |> Map.put("data_storage_operations", %{"demo-1" => %{"initial_bit" => stored}})
      end)
      |> Fixture.bind()

    Orbital.MissionReference.PlanRevision.ExecutionState.validate_source!(
      equivalent["payload"]["inputs"]
    )

    assert Checker.snapshot(equivalent)["status"] == "passed"
  end
end
