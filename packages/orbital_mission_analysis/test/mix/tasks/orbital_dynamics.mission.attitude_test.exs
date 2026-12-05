defmodule Mix.Tasks.OrbitalDynamics.Mission.AttitudeTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  import ExUnit.CaptureIO
  alias OrbitalDynamics.MissionAnalysis.ReferenceMission

  test "runs relative-path input files and writes attitude-supported profiles and transition evidence" do
    dir = Path.join(System.tmp_dir!(), "attitude-cli-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)

    on_exit(fn ->
      File.rm_rf!(dir)
      Mix.Task.reenable("orbital_dynamics.mission.attitude")
    end)

    mission =
      ReferenceMission.load!("priv/studies/reference_attitude.json") |> Map.put("duration_s", 250)

    study =
      ReferenceMission.load!("priv/studies/illumination_attitude.json")
      |> Map.put("mission_manifest", "mission.json")

    File.write!(Path.join(dir, "mission.json"), :json.encode(mission))
    study_path = Path.join(dir, "study.json")
    File.write!(study_path, :json.encode(study))
    out = Path.join(dir, "results")

    output =
      capture_io(fn ->
        Mix.Task.run("orbital_dynamics.mission.attitude", [
          "--study",
          study_path,
          "--output-dir",
          out
        ])
      end)

    assert output =~ "2/2 requests scheduled"
    report = out |> Path.join("report.json") |> File.read!() |> :json.decode()
    assert length(report["attitude_planning"]["transitions"]) == 2
    assert File.read!(Path.join(out, "README.md")) =~ "Declared kinematic assumptions only"
    assert report["execution_boundary"] == "analysis_only_no_command_execution"
  end

  @tag :tmp_dir
  test "compact proofs appear in both CLI reports", %{tmp_dir: dir} do
    {mission, study} = OrbitalDynamics.MissionAnalysis.ConstellationScaling.distinct_inputs!(6)
    File.write!(Path.join(dir, "mission.json"), :json.encode(mission))
    input = Path.join(dir, "study.json")
    File.write!(input, :json.encode(%{study | "mission_manifest" => "mission.json"}))
    out = Path.join(dir, "results")

    capture_io(fn ->
      Mix.Tasks.OrbitalDynamics.Mission.Attitude.run([
        "--study",
        input,
        "--output-dir",
        out,
        "--discovery-workers",
        "2",
        "--screen-pairs",
        "--beam-intervals",
        "--idle-battery-bounds"
      ])
    end)

    report = out |> Path.join("report.json") |> File.read!() |> :json.decode()

    assert Enum.any?(report["attitude_planning"]["resource_feasibility"]["assets"], fn {_id, row} ->
             Enum.any?(row["models"], &is_map(&1["reserve_certificate"]))
           end)

    assert File.read!(Path.join(out, "README.md")) =~ "idle bound"

    assert Enum.any?(report["attitude_planning"]["horizon_coverage"]["assets"], fn {_id, row} ->
             match?([_ | _], row["terminal_path_evidence"]["beam_interval_proofs"]) and
               match?([_ | _], row["terminal_path_evidence"]["limb_interval_proofs"])
           end)

    assert Enum.any?(
             report["analyses"],
             &get_in(&1, ["opportunity_evidence", "refined_visibility_bound"])
           )
  end
end
