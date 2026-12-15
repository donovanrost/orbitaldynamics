defmodule OrbitalWorkbench.WorkbenchTest do
  use OrbitalWorkbenchWeb.ConnCase
  alias OrbitalWorkbench.{Workbench, StudyRunner}

  setup do
    Workbench.ensure_examples!()

    %{
      craft: hd(Workbench.list_spacecraft()),
      study: Enum.find(Workbench.list_studies(), &(&1.kind == "illumination"))
    }
  end

  @tag timeout: 120_000
  test "large fleet demo is repeatable, preserves all requests and produces a real schedule" do
    {:ok, study} = Workbench.ensure_large_example!()
    assert {:ok, same} = Workbench.ensure_large_example!()
    assert same.id == study.id
    assert length(study.configuration["mission"]["assets"]) == 12
    assert length(study.configuration["mission"]["requests"]) == 36
    refute OrbitalWorkbenchWeb.WorkbenchJSON.study(study).editable
    assert {:error, _} = Workbench.update_study(study.id, %{})
    {:ok, run} = Workbench.start_run(study.id)
    on_exit(fn -> File.rm_rf!(Workbench.run_directory(run.id)) end)
    StudyRunner.execute(run)
    completed = Workbench.get_run!(run.id)
    assert completed.status == "completed", inspect(completed.error)
    assert length(completed.result["tracks"]) == 12
    assert [stage] = completed.result["stages"]
    assert length(stage["requests"]) == 36
    assert length(stage["activities"]) > 0
  end

  test "editing a reusable design cannot change captured study or run inputs", %{craft: craft} do
    params = study_params(craft.id)
    assert {:ok, study} = Workbench.create_study(params)
    assert {:ok, run} = Workbench.start_run(study.id)
    old = run.inputs
    assert {:ok, _} = Workbench.save_spacecraft(craft.id, design_params("900"))
    refute Map.has_key?(Workbench.get_spacecraft!(craft.id).configuration, "altitude_km")
    assert Workbench.get_run!(run.id).inputs == old

    assert Workbench.get_study!(study.id).configuration["mission"]["assets"]
           |> hd()
           |> Map.fetch!("altitude_km") == 600

    assert old["library_version"] != ""
  end

  test "fleets above six spacecraft can be created and edited", %{craft: craft} do
    params = study_params(craft.id) |> Map.put("fleet_size", "12")
    assert {:ok, study} = Workbench.create_study(params)
    assert length(study.configuration["mission"]["assets"]) == 12
    assert OrbitalWorkbenchWeb.WorkbenchJSON.study(study).editable
    assert {:ok, updated} = Workbench.update_study(study.id, Map.put(params, "fleet_size", "13"))
    assert length(updated.configuration["mission"]["assets"]) == 13
  end

  test "large fleets fit distinct phases within one orbit", %{craft: craft} do
    mission =
      OrbitalWorkbench.Workbench.Configuration.mission(
        Map.put(study_params(craft.id), "fleet_size", "182"),
        craft,
        Workbench.template("reference_illumination")
      )

    assert length(mission["assets"]) == 182
    assert length(Enum.uniq_by(mission["assets"], & &1["id"])) == 182
    phases = Enum.map(mission["assets"], & &1["initial_argument_of_latitude_deg"])
    assert length(Enum.uniq(phases)) == 182
    assert Enum.all?(phases, &(&1 >= 0 and &1 < 360))
  end

  test "numeric boundaries reject fractional fleets and unsupported orbit configurations", %{
    craft: craft
  } do
    assert {:error, error} =
             Workbench.create_study(Map.put(study_params(craft.id), "fleet_size", "2.5"))

    assert error =~ "whole number"

    for invalid <- ["0", "-1", "", "NaN", "12abc"] do
      assert {:error, _} =
               Workbench.create_study(Map.put(study_params(craft.id), "fleet_size", invalid))
    end

    assert {:error, error} =
             Workbench.create_study(Map.put(study_params(craft.id), "altitude_km", "NaN"))

    assert error =~ "altitude"

    assert {:error, _} =
             Workbench.create_study(Map.put(study_params(craft.id), "sample_step_s", "0"))
  end

  test "a reference run persists the real schedule, ground tracks, nulls and exportable evidence",
       %{study: study} do
    {:ok, run} = Workbench.start_run(study.id)
    on_exit(fn -> File.rm_rf!(Workbench.run_directory(run.id)) end)
    StudyRunner.execute(run)
    completed = Workbench.get_run!(run.id)
    assert completed.status == "completed", inspect(completed.error)
    assert [stage] = completed.result["stages"]
    assert length(stage["activities"]) == 1
    assert stage["planning_status"] == nil
    assert [%{"points" => points}] = completed.result["tracks"]
    assert length(points) == 301

    assert Enum.all?(
             points,
             &(&1["lat"] >= -90 and &1["lat"] <= 90 and &1["lon"] >= -180 and &1["lon"] < 180)
           )

    report =
      Workbench.run_directory(run.id)
      |> Path.join("report.json")
      |> File.read!()
      |> Jason.decode!()

    assert report["activities"] == stage["activities"]

    # Every sample keeps the checks it failed, so an infeasible sample can be explained.
    [analysis] = stage["analyses"]
    assert Enum.map(analysis["checks"], & &1["id"]) |> Enum.member?("minimum_elevation_deg")

    for sample <- analysis["samples"] do
      assert sample["feasible"] == (sample["failed_mask"] == 0)

      for [i, _actual] <- sample["near"] || [] do
        assert Enum.at(analysis["checks"], i)["id"]
        assert Bitwise.band(sample["failed_mask"], Bitwise.bsl(1, i)) != 0
      end
    end

    assert report["attitude_planning"] == nil
    assert completed.inputs == run.inputs
  end

  @tag timeout: 120_000
  test "operations expose outage and recovery as distinct actual accepted plans", %{conn: conn} do
    study = Enum.find(Workbench.list_studies(), &(&1.kind == "operations"))
    {:ok, run} = Workbench.start_run(study.id)
    on_exit(fn -> File.rm_rf!(Workbench.run_directory(run.id)) end)
    StudyRunner.execute(run)
    completed = Workbench.get_run!(run.id)
    assert completed.status == "completed", inspect(completed.error)
    assert [baseline, outage, restored, _, _] = completed.result["stages"]
    assert length(baseline["activities"]) == 3
    refute Enum.any?(outage["activities"], &(&1["request_id"] == "late-1"))
    assert Enum.any?(restored["activities"], &(&1["request_id"] == "late-1"))

    assert length(
             completed.result["operations"]["final_accepted_execution_history"]["closed_requests"]
           ) == 6

    assert length(baseline["resources"]) == 3
    assert Enum.all?(baseline["resources"], &(length(&1["points"]) > 1))

    assert File.regular?(
             Path.join(Workbench.run_directory(run.id), "step-01-execution_checkpoint.json")
           )

    # The client receives each accepted plan as its own stage, with the outage step's reasons.
    body = conn |> get(~p"/api/runs/#{run.id}") |> json_response(200)

    assert Enum.map(body["stages"], & &1["name"]) |> Enum.take(3) == [
             "Initial plan",
             "Extend with payload outage",
             "Restore payload"
           ]

    late_1 = Enum.find(Enum.at(body["stages"], 1)["requests"], &(&1["id"] == "late-1"))
    assert "no_available_opportunity" in late_1["reasons"]
    assert [%{"asset" => "demo-1", "scope" => ["illuminate"]}] = hd(body["steps"])["outages"]
    assert body["operations"]["verification"] == "passed"
    refute Map.has_key?(hd(hd(body["stages"])["activities"]), "attitude_profile")
  end

  test "a physics error becomes a failed run, retaining its captured inputs", %{study: study} do
    {:ok, run} = Workbench.start_run(study.id)
    # Persisted input snapshots cannot be rewritten through the progress API.
    unchanged = Workbench.update_run!(run, %{inputs: %{"tampered" => true}})
    assert unchanged.inputs == run.inputs
    # Model a bad captured source definition to exercise the actual runner failure path.
    bad_configuration = put_in(study.configuration, ["mission", "epoch_s"], 0)

    study =
      study
      |> Ecto.Changeset.change(configuration: bad_configuration)
      |> OrbitalWorkbench.Repo.update!()

    {:ok, run} = Workbench.start_run(study.id)
    on_exit(fn -> File.rm_rf!(Workbench.run_directory(run.id)) end)
    ExUnit.CaptureLog.capture_log(fn -> StudyRunner.execute(run) end)
    failed = Workbench.get_run!(run.id)
    assert failed.status == "failed"
    assert is_binary(failed.error)
    assert failed.result == nil
    assert File.regular?(Path.join(Workbench.run_directory(run.id), "inputs.json"))
  end

  test "bundled example copies remain identical to the standalone library studies" do
    packages = Path.expand("../../../../packages", __DIR__)

    for name <-
          ~w(reference_illumination reflect_like_assessment_reference reflect_like_assessment_planning reflect_like_assessment_operations) do
      assert Workbench.template(name) ==
               Orbital.MissionReference.ReferenceMission.load!(
                 Path.join([packages, "orbital_mission_reference/priv/studies", "#{name}.json"])
               )
    end
  end

  defp study_params(craft_id),
    do: %{
      "name" => "Saved study",
      "spacecraft_id" => craft_id,
      "fleet_size" => "1",
      "duration_s" => "6000",
      "sample_step_s" => "20",
      "latitude_deg" => "0",
      "longitude_deg" => "-79.222322111382",
      "service_duration_s" => "40",
      "minimum_irradiance" => "0.0001",
      "target_radius_km" => "1"
    }

  defp design_params(altitude),
    do: %{
      "name" => "Edited craft",
      "altitude_km" => altitude,
      "node_hour" => "18",
      "dry_mass_kg" => "250",
      "energy_wh" => "100",
      "mirror_area_m2" => "400",
      "mirror_dimension_m" => "20",
      "reflectivity" => "0.9",
      "tracking_rate" => "2"
    }
end
