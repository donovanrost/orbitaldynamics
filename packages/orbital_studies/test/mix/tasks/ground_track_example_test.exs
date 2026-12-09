defmodule Orbital.Studies.GroundTrackExampleTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO
  alias Mix.Tasks.Orbital.Studies.Run

  test "the public ground-track example reproduces its four isolated crossings" do
    output =
      Path.join(System.tmp_dir!(), "ground-track-#{System.unique_integer([:positive])}.json")

    on_exit(fn -> File.rm(output) end)

    capture_io(fn ->
      Run.run([
        "--manifest",
        "../orbital_fixtures/studies/ground_track_crossings.json",
        "--output",
        output
      ])
    end)

    result = :json.decode(File.read!(output))
    stored = :json.decode(File.read!("study_results/ground_track_crossings.json"))
    assert result["errors"] == []
    assert length(result["ground_track_crossings"]) == 4
    assert result["ground_track_crossings"] == stored["ground_track_crossings"]
  end
end
