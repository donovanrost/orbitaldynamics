defmodule Orbital.Studies.EarthOrientationStudyTest do
  use ExUnit.Case, async: true
  alias Orbital.Studies.{Manifest, ResultArtifact, Runner}

  @moduletag :tmp_dir
  test "resolves a manifest-relative snapshot and carries its coverage and quality into the result",
       %{tmp_dir: dir} do
    records = File.read!("../orbital_astro/test/fixtures/earth_orientation/leap.txt")
    File.write!(Path.join(dir, "eop.txt"), records)
    sha = Base.encode16(:crypto.hash(:sha256, records), case: :lower)
    epoch = %{"seconds_since_j2000" => (57753.5 - 51544.5) * 86400, "scale" => "utc"}

    source = %{
      "path" => "eop.txt",
      "sha256" => sha,
      "retrieved_on" => "2026-12-01",
      "as_of" => "2026-12-03",
      "max_age_days" => 2,
      "predicted" => "reject"
    }

    manifest = %{
      "schema_version" => 1,
      "study_id" => "eop_study",
      "outputs" => ["access_windows"],
      "scenarios" => [
        %{
          "generator" => "circular_leo",
          "count" => 1,
          "duration_s" => 120,
          "output_step_s" => 60,
          "epoch" => epoch
        }
      ],
      "ground_stations" => [%{"id" => "equator", "latitude_deg" => 0, "longitude_deg" => 0}],
      "earth_orientation" => source
    }

    path = Path.join(dir, "manifest.json")
    File.write!(path, :json.encode(manifest))
    assert {:ok, m} = Manifest.from_file(path)
    assert {:ok, result} = Runner.run(m.study, m.run_opts)
    assert result.errors == []
    evidence = ResultArtifact.build(result).assumptions["earth_orientation"]
    assert evidence["sha256"] == sha
    assert evidence["predicted"] == "reject"
    assert evidence["column_set"] == "bulletin_a"
    assert evidence["bracket_node_status_counts"]["ut1"] == %{"observed" => 2}

    File.write!(path, :json.encode(put_in(manifest, ["earth_orientation", "max_age_days"], 1)))
    assert {:error, {:stale_earth_orientation, 2}} = Manifest.from_file(path)
  end
end
