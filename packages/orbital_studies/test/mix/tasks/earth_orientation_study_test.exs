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

    alias Orbital.Studies.DatasetLock
    assert {:ok, lock} = DatasetLock.from_result(ResultArtifact.build(result))
    assert Enum.map(lock, & &1["role"]) == ~w(earth_orientation erfa_iau2006_2000a leap_seconds)
    compact = Enum.map(lock, &Map.delete(&1, "dataset"))
    File.write!(Path.join(dir, "moved.txt"), records)

    locked =
      manifest
      |> put_in(["earth_orientation", "path"], "moved.txt")
      |> Map.put("datasets", compact)

    File.write!(path, :json.encode(locked))
    assert {:ok, moved} = Manifest.from_file(path)
    assert {:ok, _} = Runner.run(moved.study, moved.run_opts)

    c04 = File.read!("../orbital_astro/test/fixtures/earth_orientation/c04.txt")
    File.write!(Path.join(dir, "c04.txt"), c04)

    c04_source =
      Map.merge(source, %{
        "path" => "c04.txt",
        "format" => "eop_c04",
        "sha256" => Base.encode16(:crypto.hash(:sha256, c04), case: :lower)
      })

    File.write!(path, :json.encode(Map.put(manifest, "earth_orientation", c04_source)))
    assert {:ok, c04_manifest} = Manifest.from_file(path)
    assert {:ok, c04_result} = Runner.run(c04_manifest.study, c04_manifest.run_opts)
    assert c04_result.errors == []

    assert {:ok, [binding | _] = c04_lock} =
             DatasetLock.from_result(ResultArtifact.build(c04_result))

    assert binding["selection"] == %{"column_set" => "c04", "format" => "eop_c04"}
    assert "iers.eop.c04@sha256:" <> _ = binding["ref"]

    assert {:error, {:dataset_ref_mismatch, "earth_orientation", _, _}} =
             Runner.run(m.study, Keyword.put(m.run_opts, :expected_datasets, c04_lock))

    [eop | baseline] = compact

    {:ok, bulletin_b} =
      Orbital.Astro.EarthOrientation.Series.parse(records,
        column_set: :bulletin_b,
        retrieved_on: ~D[2026-12-01]
      )

    assert {:error, {:dataset_selection_mismatch, "earth_orientation", _, _, _}} =
             Runner.run(
               m.study,
               Keyword.merge(m.run_opts,
                 earth_orientation: bulletin_b,
                 expected_datasets: compact
               )
             )

    [erfa, leap] = baseline
    stale = "iers.leap_seconds@sha256:" <> String.duplicate("0", 64)

    assert {:error, {:dataset_ref_mismatch, "leap_seconds", ^stale, _}} =
             DatasetLock.verify([eop, erfa, Map.put(leap, "ref", stale)], lock)

    assert {:error, {:extra_dataset, "earth_orientation", nil, _}} =
             DatasetLock.verify(baseline, lock)

    assert {:error, {:missing_dataset, "earth_orientation", _, nil}} =
             DatasetLock.verify(lock, baseline)

    assert {:error, {:duplicate_dataset_role, "earth_orientation"}} =
             DatasetLock.verify([eop | compact], lock)

    assert {:error, :no_dataset_lock_recorded} = DatasetLock.from_result(%{"run" => %{}})

    File.write!(
      path,
      :json.encode(Map.put(manifest, "datasets", [%{"role" => "missing_fields"}]))
    )

    assert {:error, :invalid_dataset_lock_entry} = Manifest.from_file(path)

    checkpoint = Path.join(dir, "checkpoint.json")

    assert {:ok, _} =
             Runner.run(
               m.study,
               Keyword.put(m.run_opts, :checkpoint, %{path: checkpoint, mode: :create})
             )

    {:ok, changed} =
      Orbital.Astro.EarthOrientation.Series.parse(records <> "\n", retrieved_on: ~D[2026-12-01])

    changed_opts = Keyword.put(m.run_opts, :earth_orientation, changed)

    assert {:error, {:dataset_ref_mismatch, "earth_orientation", _, _}} =
             Runner.run(m.study, Keyword.put(changed_opts, :expected_datasets, lock))

    assert {:error, {:checkpoint_identity_mismatch, "datasets", _, _}} =
             Runner.run(
               m.study,
               Keyword.put(changed_opts, :checkpoint, %{path: checkpoint, mode: :resume})
             )

    File.write!(path, :json.encode(put_in(manifest, ["earth_orientation", "max_age_days"], 1)))
    assert {:error, {:stale_earth_orientation, 2}} = Manifest.from_file(path)
  end

  test "distributed workers must supply the coordinator's compiled baseline" do
    alias Orbital.Studies.DatasetLock
    assert :ok = DatasetLock.verify_node(node())
    [erfa, leap] = DatasetLock.baseline()
    changed = "iers.leap_seconds@sha256:" <> String.duplicate("0", 64)
    stale = leap |> Map.delete("dataset") |> Map.put("ref", changed)

    assert {:error, {:node_dataset_mismatch, :worker, "leap_seconds", _, ^changed}} =
             DatasetLock.compare_baseline(:worker, [erfa, stale])
  end
end
