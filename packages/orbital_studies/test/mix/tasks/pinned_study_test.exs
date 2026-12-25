defmodule Orbital.Studies.PinnedStudyTest do
  use ExUnit.Case, async: true
  alias Orbital.Studies.{DatasetLock, Manifest, Runner, ResultArtifact}
  alias Orbital.Artifact.Encoding
  alias Orbital.Foundation.LeapSeconds

  @bytes File.read!("../orbital_foundation/test/support/Leap_Second.dat")
  @future String.replace(@bytes, "28 June 2027", "1 January 2028") <> "61587.0 1 7 2027 38\n"
  @moduletag :tmp_dir

  defp manifest(t) do
    %{
      "schema_version" => 1,
      "study_id" => "pinned",
      "outputs" => ["access_windows"],
      "ground_stations" => [%{"id" => "station", "latitude_deg" => 0, "longitude_deg" => 0}],
      "scenarios" => [
        %{
          "generator" => "circular_leo",
          "count" => 1,
          "duration_s" => 120,
          "output_step_s" => 60,
          "epoch" => Orbital.Foundation.Epoch.to_map(Orbital.Foundation.Epoch.new!(t, :utc))
        }
      ]
    }
  end

  test "explicit compiled publication preserves nominal and series artifacts and checkpoints", %{
    tmp_dir: dir
  } do
    {:ok, series} =
      Orbital.Astro.EarthOrientation.Series.parse(
        File.read!("../orbital_astro/test/fixtures/earth_orientation/leap.txt")
      )

    for {scale, t, orientation} <- [
          {"tdb", 867_672_100, []},
          {"utc", 536_500_860, [earth_orientation: series]}
        ] do
      input = put_in(manifest(t), ["scenarios", Access.at(0), "epoch", "scale"], scale)
      {:ok, m} = Manifest.from_map(input)

      runs =
        for pin <- [[], [leap_seconds: LeapSeconds.table()]] do
          path = Path.join(dir, "#{scale}-#{length(pin)}.json")

          opts =
            [
              run_id: "same",
              manifest: %{
                sha256: Encoding.sha256_hex(:json.encode(input) |> IO.iodata_to_binary())
              },
              checkpoint: %{path: path, mode: :create},
              batch_propagation: false
            ] ++ orientation ++ pin ++ m.run_opts

          assert {:ok, r} = Runner.run(m.study, opts)
          assert r.errors == []
          # Remove wall-clock data before computing payload byte counts.
          stable_result =
            r
            |> update_in(
              [Access.key!(:metadata), :run],
              &Map.drop(&1, ~w(started_at completed_at duration_ms))
            )
            |> update_in(
              [Access.key!(:metadata), :run, "metadata"],
              &Map.delete(&1, "phase_timings_ms")
            )

          artifact = ResultArtifact.build(stable_result, generated_at: ~U[2027-07-01 00:00:00Z])

          assert artifact.run["assumptions"]["backend_selection_policy"]["backend"] ==
                   "scalar_elixir"

          {:ok, lock} = DatasetLock.from_result(artifact)

          {artifact, lock, Encoding.sha256_hex(File.read!(path))}
        end

      [default, explicit] = runs
      assert default == explicit
    end
  end

  test "portable manifest, inferred series pin, worker revalidation and ground access", %{
    tmp_dir: dir
  } do
    eop = File.read!("../orbital_astro/test/fixtures/earth_orientation/leap.txt")

    shifted =
      Regex.replace(~r/^.{7}(5775[1-6])\.00/m, eop, fn _, mjd ->
        day = String.to_integer(mjd) + 3833
        d = Date.add(~D[1858-11-17], day)
        "27 #{d.month}#{String.pad_leading(to_string(d.day), 2)} #{day}.00"
      end)

    path = Path.join(dir, "study.json")
    File.write!(Path.join(dir, "eop"), shifted)
    File.write!(Path.join(dir, "leaps"), @future)

    input =
      manifest(867_671_940)
      |> Map.put("earth_orientation", %{"path" => "eop", "sha256" => Encoding.sha256_hex(shifted)})

    spec = %{
      "path" => "leaps",
      "format" => "leap_second_dat",
      "sha256" => Encoding.sha256_hex(@future),
      "retrieved_on" => "2027-05-01"
    }

    File.write!(path, :json.encode(Map.put(input, "leap_seconds", spec)))
    assert {:ok, m} = Manifest.from_file(path)
    h = m.run_opts[:leap_seconds]
    assert :ok = DatasetLock.verify_node(node(), h)

    assert {:error, {:node_dataset_check_failed, _, :leap_table_mismatch}} =
             DatasetLock.verify_node(node(), %{h | entries: []})

    assert {:ok, r} = Runner.run(m.study, m.run_opts)
    assert r.errors == []
    artifact = ResultArtifact.build(r)
    assert {:ok, lock} = DatasetLock.from_result(artifact)
    assert artifact.assumptions["earth_orientation"]["leap_table_sha256"] == spec["sha256"]
    assert List.last(lock)["ref"] == "iers.leap_seconds@sha256:" <> spec["sha256"]

    assert {:ok, ^lock} =
             Runner.bound_datasets(m.study, Keyword.delete(m.run_opts, :leap_seconds))

    assert {:error, :leap_table_mismatch} =
             Runner.bound_datasets(
               m.study,
               Keyword.put(m.run_opts, :leap_seconds, LeapSeconds.table())
             )

    assert {:error, {:leap_table_eop_mismatch, 61587}} =
             Manifest.from_map(put_in(input, ~w(earth_orientation path), Path.join(dir, "eop")))

    File.write!(Path.join(dir, "leaps"), @future <> "# changed")
    assert {:error, _} = Manifest.from_file(path)
  end

  test "SPK preparation and lunar event queries use the same historical table", %{tmp_dir: dir} do
    kernel = "../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp"

    descriptor = %{
      "path" => kernel,
      "bodies" => ["sun", "moon"],
      "sha256" => Encoding.sha256_hex(File.read!(kernel))
    }

    bytes =
      Regex.replace(~r/    57754.*\n/, @bytes, "")
      |> String.replace("28 June 2027", "1 January 2017")

    path = Path.join(dir, "historical.dat")
    File.write!(path, bytes)

    spec = %{
      "path" => path,
      "sha256" => Encoding.sha256_hex(bytes),
      "format" => "leap_second_dat"
    }

    source =
      manifest(839_826_960)
      |> Map.put("outputs", ["eclipses"])
      |> Map.put("eclipse_ephemeris", descriptor)

    {:ok, default} = Manifest.from_map(source)
    {:ok, pinned} = Manifest.from_map(Map.put(source, "leap_seconds", spec))

    for body <- [:sun, :moon] do
      a = default.run_opts[:eclipse_positions][body]
      b = pinned.run_opts[:eclipse_positions][body]
      assert_in_delta a.lo - b.lo, 1, 0.000001
      assert_in_delta a.hi - b.hi, 1, 0.000001
    end

    assert {:ok, %{errors: []}} = Runner.run(pinned.study, pinned.run_opts)
  end

  test "an eclipse span on the UTC axis detects a pinned discontinuity" do
    {:ok, h} = LeapSeconds.pin(@future, :leap_second_dat, Encoding.sha256_hex(@future))
    {:ok, m} = Manifest.from_map(Map.put(manifest(867_671_940), "outputs", ["eclipses"]))
    assert {:ok, %{errors: []}} = Runner.run(m.study, m.run_opts)

    assert {:ok, %{errors: [%{error: :utc_span_crosses_leap_second}]}} =
             Runner.run(m.study, Keyword.put(m.run_opts, :leap_seconds, h))
  end

  test "expiry policy, replay and checkpoint digest follow the effective publication" do
    bytes = String.replace(@bytes, "28 June 2027", "1 January 2020")
    {:ok, h} = LeapSeconds.pin(bytes, :leap_second_dat, Encoding.sha256_hex(bytes))
    {:ok, m} = Manifest.from_map(manifest(631_108_800))
    opts = Keyword.put(m.run_opts, :leap_seconds, h)
    assert {:ok, r} = Runner.run(m.study, opts)

    assert [%{check: :leap_table_expiry, outcome: :warn, ref: ref}] =
             r.assumptions.reference_data_checks.findings

    assert ref == Orbital.Artifact.Dataset.ref(h.dataset)
    {:ok, eclipse} = Manifest.from_map(Map.put(manifest(631_108_800), "outputs", ["eclipses"]))
    {:ok, er} = Runner.run(eclipse.study, Keyword.put(eclipse.run_opts, :leap_seconds, h))

    binding =
      ResultArtifact.build(er).assumptions["model_validation_inputs"]["event.eclipses.conical"]

    assert [%{"check" => "leap_table_expiry", "ref" => ^ref}] = binding["findings"]
    assert {:ok, lock} = Runner.bound_datasets(m.study, opts)
    assert {:ok, default} = Runner.bound_datasets(m.study, m.run_opts)
    assert default == DatasetLock.baseline()
    refute DatasetLock.digest(lock) == DatasetLock.digest(default)

    for other <- [m.run_opts, Keyword.put(m.run_opts, :leap_seconds, LeapSeconds.table())] do
      assert {:error, {:dataset_ref_mismatch, "leap_seconds", ^ref, _}} =
               Runner.verify_reference_inputs(m.study, other, lock)
    end

    strict =
      Keyword.put(opts, :reference_data_policy, %{"leap_seconds" => %{"beyond_expiry" => "fail"}})

    assert {:error, {:reference_data_check_failed, _}} =
             Runner.verify_reference_inputs(m.study, strict, lock)
  end
end
