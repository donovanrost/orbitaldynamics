defmodule Orbital.Studies.EarthOrientationStudyTest do
  use ExUnit.Case, async: true
  alias Orbital.Studies.{Manifest, ResultArtifact, Runner}

  @moduletag :tmp_dir
  test "resolves a manifest-relative snapshot and carries its coverage and quality into the result",
       %{tmp_dir: dir} do
    records = File.read!("../orbital_astro/test/fixtures/earth_orientation/leap.txt")
    File.write!(Path.join(dir, "eop.txt"), records)
    sha = Base.encode16(:crypto.hash(:sha256, records), case: :lower)

    epoch =
      Orbital.Foundation.Epoch.to_map(
        Orbital.Foundation.Epoch.new!((57753.5 - 51544.5) * 86400, :utc)
      )

    source = %{
      "path" => "eop.txt",
      "sha256" => sha,
      "retrieved_on" => "2026-12-01"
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
      "reference_data_policy" => %{
        "as_of" => "2026-12-03",
        "earth_orientation" => %{
          "predicted" => "fail",
          "snapshot_age" => %{"max_days" => 2, "on_exceed" => "fail"}
        }
      },
      "earth_orientation" => source
    }

    path = Path.join(dir, "manifest.json")
    File.write!(path, :json.encode(manifest))
    assert {:ok, m} = Manifest.from_file(path)
    assert {:ok, result} = Runner.run(m.study, m.run_opts)
    assert result.errors == []
    evidence = ResultArtifact.build(result).assumptions["earth_orientation"]
    assert evidence["sha256"] == sha

    assert result.assumptions.reference_data_checks.policy["earth_orientation"]["predicted"] ==
             "fail"

    assert evidence["column_set"] == "bulletin_a"

    assert evidence["subdaily"] == %{
             "ocean_tides" => "ORTHO_EOP/CNMTX",
             "polar_libration" => "PMSDNUT2"
           }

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
    assert {:ok, replay} = Runner.run(moved.study, moved.run_opts)
    assert replay.assumptions.reference_data_checks == result.assumptions.reference_data_checks

    c04 = File.read!("../orbital_astro/test/fixtures/earth_orientation/c04.txt")
    File.write!(Path.join(dir, "c04.txt"), c04)

    c04_source =
      Map.merge(source, %{
        "path" => "c04.txt",
        "format" => "eop_c04",
        "subdaily" => ["ut1_libration"],
        "sha256" => Base.encode16(:crypto.hash(:sha256, c04), case: :lower)
      })

    File.write!(path, :json.encode(Map.put(manifest, "earth_orientation", c04_source)))
    assert {:ok, c04_manifest} = Manifest.from_file(path)
    assert {:ok, c04_result} = Runner.run(c04_manifest.study, c04_manifest.run_opts)
    assert c04_result.errors == []

    assert {:ok, [binding | _] = c04_lock} =
             DatasetLock.from_result(ResultArtifact.build(c04_result))

    assert binding["selection"] == %{
             "column_set" => "c04",
             "format" => "eop_c04",
             "subdaily" => "ut1_libration"
           }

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

    equivalent_run = Keyword.put(m.run_opts, :checkpoint, %{path: checkpoint, mode: :resume})

    changed_policy =
      put_in(m.run_opts[:reference_data_policy], ["earth_orientation", "predicted"], "allow")

    assert {:error, {:checkpoint_identity_mismatch, "run_options", _, _}} =
             Runner.run(
               m.study,
               Keyword.put(equivalent_run, :reference_data_policy, changed_policy)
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

    File.write!(
      path,
      :json.encode(
        put_in(
          manifest,
          ["reference_data_policy", "earth_orientation", "snapshot_age", "max_days"],
          1
        )
      )
    )

    assert {:ok, stale} = Manifest.from_file(path)

    assert {:error, {:reference_data_check_failed, %{findings: findings}}} =
             Runner.run(stale.study, stale.run_opts)

    assert Enum.any?(
             findings,
             &match?(%{check: :snapshot_age, outcome: :fail, measurement: 2}, &1)
           )
  end

  test "records the forecast inputs actually used and enforces strict lead limits" do
    alias Orbital.Astro.EarthOrientation.Series

    {:ok, s} =
      Series.parse(File.read!("../orbital_astro/test/fixtures/earth_orientation/prediction.txt"))

    epoch = (61378 - 51544.5) * 86400
    {:ok, m} = manifest_at(epoch, :utc, 21600)
    opts = Keyword.put(m.run_opts, :earth_orientation, s)
    assert {:ok, result} = Runner.run(m.study, opts)
    checks = ResultArtifact.build(result).assumptions["reference_data_checks"]
    assert checks["summary"]["warning_count"] == 1
    assert checks["summary"]["relies_on_predicted"]
    assert Enum.find(checks["findings"], &(&1["check"] == "predicted"))["measurement"]["ut1"] == 2

    for {action, expected} <- [{"fail", :fail}, {"allow", :allow}] do
      options =
        Keyword.put(opts, :reference_data_policy, %{
          "earth_orientation" => %{"predicted" => action}
        })

      checks =
        case Runner.run(m.study, options) do
          {:ok, result} -> result.assumptions.reference_data_checks
          {:error, {:reference_data_check_failed, checks}} -> checks
        end

      assert Enum.any?(checks.findings, &(&1.check == :predicted and &1.outcome == expected))
      assert checks.summary.relies_on_predicted
    end

    for {limit, expected} <- [{9.25, :ok}, {9.24999, :error}] do
      p = %{
        "earth_orientation" => %{
          "prediction_lead" => %{"max_days" => limit, "on_exceed" => "fail"}
        }
      }

      assert elem(Runner.run(m.study, Keyword.put(opts, :reference_data_policy, p)), 0) ==
               expected
    end
  end

  test "UTC expiry uses the exact instant and nominal dynamical studies skip the check" do
    expiry = Orbital.Foundation.LeapSeconds.provenance().expires_at_utc_s

    for {scale, duration, expired} <- [{:utc, 9, false}, {:utc, 10, true}, {:tdb, 10, false}] do
      {:ok, m} = manifest_at(expiry - 10, scale, duration)
      assert {:ok, result} = Runner.run(m.study, m.run_opts)
      assert result.assumptions.reference_data_checks.summary.leap_table_extrapolated == expired
    end

    {:ok, m} = manifest_at(expiry, :utc, 1)

    assert {:error, {:reference_data_check_failed, checks}} =
             Runner.run(
               m.study,
               Keyword.put(m.run_opts, :reference_data_policy, %{
                 "leap_seconds" => %{"beyond_expiry" => "fail"}
               })
             )

    assert [%{check: :leap_table_expiry, outcome: :fail}] = checks.findings

    for invalid <- [
          %{"bad" => 1},
          %{"earth_orientation" => %{"predicted" => "reject"}},
          %{"sgp4_elements" => %{"element_age" => %{"max_days" => -1, "on_exceed" => "warn"}}}
        ] do
      assert {:error, {:invalid_field, _}} =
               Runner.run(m.study, Keyword.put(m.run_opts, :reference_data_policy, invalid))
    end
  end

  defp manifest_at(epoch, scale, duration) do
    Manifest.from_map(%{
      "schema_version" => 1,
      "study_id" => "coverage",
      "outputs" => ["trajectories"],
      "scenarios" => [
        %{
          "generator" => "circular_leo",
          "count" => 1,
          "duration_s" => duration,
          "output_step_s" => duration,
          "epoch" => Orbital.Foundation.Epoch.to_map(Orbital.Foundation.Epoch.new!(epoch, scale))
        }
      ]
    })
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
