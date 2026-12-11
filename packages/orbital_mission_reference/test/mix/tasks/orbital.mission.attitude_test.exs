defmodule Mix.Tasks.Orbital.Mission.AttitudeTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO
  alias Orbital.MissionReference.ReferenceMission

  test "runs relative-path input files and writes attitude-supported profiles and transition evidence" do
    dir = Path.join(System.tmp_dir!(), "attitude-cli-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)

    on_exit(fn ->
      File.rm_rf!(dir)
      Mix.Task.reenable("orbital.mission.attitude")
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
        Mix.Task.run("orbital.mission.attitude", [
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
  test "streams complete evidence to the file named by the published report", %{tmp_dir: dir} do
    options = [
      "--study",
      "priv/studies/small_constellation_planning.json",
      "--output-dir",
      dir,
      "--stream-evidence",
      "--discovery-workers",
      "2"
    ]

    capture_io(fn -> Mix.Tasks.Orbital.Mission.Attitude.run(options) end)
    report = Path.join(dir, "report.json") |> File.read!() |> :json.decode()

    rows =
      Path.join(dir, report["evidence_file"]) |> File.stream!(:line) |> Enum.map(&:json.decode/1)

    assert Enum.frequencies_by(rows, & &1["section"]) ==
             %{"discovery" => 6, "horizon_coverage" => 6, "resource_feasibility" => 6}

    assert report["analyses"] == []

    assert report["sparse_discovery"]["indexed_exclusions"] ==
             Enum.sum(
               for row <- rows, row["section"] == "discovery", do: row["indexed_exclusions"]
             )

    assert Path.wildcard(Path.join(dir, "*.partial")) == []
  end

  @tag :tmp_dir
  test "a typed streaming rejection cleans staged evidence before publication", %{tmp_dir: dir} do
    path = Path.join(dir, "budget.json")

    fields = %{
      workers: 2,
      batch_work: 100_000,
      mission_work: 1_000_000,
      spool_bytes: 16_000_000,
      retained_bytes: 16_000_000,
      result_bytes: 16_000_000,
      output_bytes: 1,
      replay_evaluations: 1_000_000
    }

    File.write!(path, :json.encode(fields))

    args = [
      "--study",
      "priv/studies/small_constellation_planning.json",
      "--output-dir",
      dir,
      "--stream-evidence",
      "--admission",
      path
    ]

    rejection =
      assert_raise Orbital.MissionAnalysis.Admission.Rejection, fn ->
        Mix.Tasks.Orbital.Mission.Attitude.run(args)
      end

    assert rejection.budget == :output_bytes
    assert File.ls!(dir) == ["budget.json"]
    File.write!(path, :json.encode(%{fields | output_bytes: 32_000_000}))
    capture_io(fn -> Mix.Tasks.Orbital.Mission.Attitude.run(args) end)
    report = ReferenceMission.load!(Path.join(dir, "report.json"))
    assert File.exists?(Path.join(dir, report["evidence_file"]))
  end

  @tag :tmp_dir
  test "compact proofs appear in both CLI reports", %{tmp_dir: dir} do
    {mission, study} = Orbital.MissionReference.ConstellationScaling.distinct_inputs!(6)
    File.write!(Path.join(dir, "mission.json"), :json.encode(mission))
    input = Path.join(dir, "study.json")
    File.write!(input, :json.encode(%{study | "mission_manifest" => "mission.json"}))
    out = Path.join(dir, "results")

    capture_io(fn ->
      Mix.Tasks.Orbital.Mission.Attitude.run([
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
