defmodule Mix.Tasks.OrbitalDynamics.Mission.RunTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  import ExUnit.CaptureIO

  setup do
    on_exit(fn -> Mix.Task.reenable("orbital_dynamics.mission.run") end)
    :ok
  end

  test "writes the complete standalone analysis report" do
    directory = Path.join(System.tmp_dir!(), "mission-cli-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(directory) end)
    output = Path.join(directory, "report.json")

    text =
      capture_io(fn ->
        Mix.Task.run("orbital_dynamics.mission.run", [
          "--manifest",
          "priv/studies/reference_illumination.json",
          "--output",
          output
        ])
      end)

    assert text =~ "1/1 requests scheduled"

    assert %{"format" => "mission_analysis.v1", "activities" => [_]} =
             output |> File.read!() |> :json.decode()
  end

  @tag :tmp_dir
  test "compact concurrent output contains the complete projected report", %{tmp_dir: dir} do
    alias OrbitalDynamics.MissionAnalysis.ReferenceMission
    path = "priv/studies/small_constellation.json"
    output = Path.join(dir, "compact.json")
    config = ReferenceMission.load!(path)
    expected = ReferenceMission.run!(config, include_samples: false)

    capture_io(fn ->
      Mix.Tasks.OrbitalDynamics.Mission.Run.run([
        "--manifest",
        path,
        "--output",
        output,
        "--compact",
        "--discovery-workers",
        "2"
      ])
    end)

    assert output |> File.read!() |> :json.decode() == expected
  end

  @tag :tmp_dir
  test "screen-pairs emits compact evidence through the CLI", %{tmp_dir: dir} do
    alias OrbitalDynamics.MissionAnalysis.ReferenceMission
    config = ReferenceMission.load!("priv/studies/reference_illumination.json")
    [r] = config["requests"]
    start = config["epoch_s"] + config["duration_s"] + 100
    r = %{r | "starts_at_s" => start, "ends_at_s" => start + r["duration_s"]}
    input = Path.join(dir, "mission.json")
    output = Path.join(dir, "screened.json")
    File.write!(input, :json.encode(%{config | "requests" => [r]}))

    capture_io(fn ->
      Mix.Tasks.OrbitalDynamics.Mission.Run.run([
        "--manifest",
        input,
        "--output",
        output,
        "--screen-pairs"
      ])
    end)

    [pair] = File.read!(output) |> :json.decode() |> Map.fetch!("analyses")
    assert pair["status"] == "no_ephemeris_samples_in_request_window"
    assert pair["sampled_pair_screen"]["samples_in_request_window"] == 0
    refute Map.has_key?(pair, "samples")
  end

  test "requires distinct manifest/output paths and rejects unrecognized options" do
    assert_raise Mix.Error, fn -> Mix.Tasks.OrbitalDynamics.Mission.Run.run(["--unknown"]) end

    assert_raise Mix.Error, fn ->
      Mix.Tasks.OrbitalDynamics.Mission.Run.run([
        "--manifest",
        "priv/studies/reference_imaging.json",
        "--output",
        "priv/studies/reference_imaging.json"
      ])
    end
  end
end
