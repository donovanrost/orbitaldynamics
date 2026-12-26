defmodule OrbitalDynamics.ModelValidationReportTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Catalog
  alias Orbital.Assurance.ModelValidation
  alias Orbital.Evidence.ModelReport

  @ids ~w(conjunction.collision_probability_2d conjunction.collision_probability_2d.pc_circle_sweep conjunction.encounter_duration conjunction.max_probability_scaling conjunction.pc2d_offset_variation conjunction.pc3d environment.earth_rotation.cio environment.earth_rotation.cio.reference_samples environment.earth_rotation.teme environment.frames.equinox event.access_windows event.access_windows.bracketed_bisection event.eclipses event.eclipses.conical event.ground_track_crossings event.target_visibility force_model.atmospheric_drag geometry.geodetic_conversion geometry.wgs84_station integrator.dop853 integrator.variational mission_analysis.model.illumination.flat_mirror_illumination.v1 mission_analysis.resource.battery.equivalent_circuit_v1 mission_analysis.resource.battery.ideal_energy_balance_v1 mission_analysis.resource.battery.rate_limited_energy_balance_v2 mission_analysis.resource.reaction_wheels.wheel_array_momentum.v2 mission_analysis.resource_generation.solar_array.body_fixed_solar_array_v1 mission_analysis.resource_generation.solar_array.electrical_solar_array_v1 mission_analysis.resource_generation.solar_array.rated_assembly_v2 mission_analysis.resource_generation.solar_array.rated_cell_v2 mission_analysis.solar_array_drive.solar_array_drive_v1 orbit_data.ccsds_oem_kvn orbit_data.ccsds_opm_kvn orbit_data.simple_json orbit_data.tle_metadata propagator.j2 propagator.j2_drag propagator.j2_drag.orekit_envelope propagator.sgp4 propagator.two_body propagator.two_body_drag propagator.two_body_nx time.scales)

  test "scoped claims retain the same input roles as their base" do
    records = ModelValidation.registry()

    for id <-
          ~w(propagator.j2_drag.orekit_envelope environment.earth_rotation.cio.reference_samples) do
      claim = records[id]
      assert claim["input_roles"] != nil
      assert claim["input_roles"] == records[claim["refines"]]["input_roles"]

      issues =
        ModelValidation.RecordSpec.semantic_checks(Map.delete(claim, "input_roles"), "claim")

      assert inspect(issues) =~ "same implementation and input roles"
    end
  end

  test "standalone samples require nonempty, isolated evidence" do
    id = "geometry.geodetic_conversion"
    claim = ModelValidation.registry()[id]
    refute Map.has_key?(claim, "refines")
    assert length(claim["scope"]["regions"]) == 21
    assert {:ok, %{"status" => "fail"}} = ModelReport.build(%{id => claim}, %{}, %{})
    [first | _] = claim["scope"]["regions"]

    for regions <- [[], [Map.put(first, "evidence", [])]] do
      bad = put_in(claim, ["scope", "regions"], regions)
      issues = ModelValidation.RecordSpec.semantic_checks(bad, "claim")

      assert Enum.any?(
               issues,
               &(&1["path"] == "claim.scope" and
                   not String.contains?(&1["message"], "must match registered"))
             )
    end
  end

  test "the probability oracle is pinned separately and its published spread has no grade" do
    report = read("model_validation_report")
    pc = report["sources"]["cara.pc_circle_sweep"]["artifact"]
    duration = report["sources"]["cara.linear_conj_duration"]["artifact"]
    assert pc["groups"]["pc.*.relative"]["count"] == 7
    assert pc["groups"]["pc.*.relative"]["tolerance"] == 2.0e-8

    assert Enum.frequencies_by(pc["reference_spread"], & &1["case"]) == %{
             "Omitron 1" => 1,
             "Sweep" => 7
           }

    assert Enum.all?(pc["reference_spread"], &(Map.take(&1, ~w(status tolerance)) == %{}))
    assert Enum.any?(pc["reference_spread"], &((&1["relative_spread"] || 0) > 2.7e-4))
    assert duration["groups"]["window.*.relative"]["count"] == 82
    assert duration["groups"]["window.*.undefined"]["count"] == 2
    assert duration["groups"]["duration.*.start_relative"]["tolerance"] == 5.0e-8
    assert duration["groups"]["duration.*.end_relative"]["count"] == 2
    bad = Map.put(pc, "integral_dataset", pc["dataset"])
    report = put_in(report, ["sources", "cara.pc_circle_sweep", "artifact"], bad)

    report =
      put_in(
        report,
        ["sources", "cara.pc_circle_sweep", "artifact_sha256"],
        Orbital.Artifact.Encoding.content_digest(bad)
      )

    assert {:error, _} = Catalog.validate(report)
  end

  test "replay distinguishes stale record versions and digests from unknown datasets" do
    report = read("model_validation_report")
    path = ["models", "propagator.sgp4", "claim", "datasets"]
    [dataset | rest] = get_in(report, path)
    [id, digest] = String.split(dataset["ref"], "@sha256:")

    for {bad, reason} <- [
          {%{dataset | "version" => "2"}, :version_mismatch},
          {%{dataset | "ref" => id <> "@sha256:" <> String.duplicate("0", 64)}, :digest_mismatch},
          {%{dataset | "ref" => "truth.unknown@sha256:" <> digest}, :unregistered_dataset}
        ] do
      assert {:error, errors} = Catalog.validate(put_in(report, path, [bad | rest]))
      assert inspect(errors) =~ Atom.to_string(reason)
      assert inspect(errors) =~ hd(String.split(bad["ref"], "@sha256:"))
    end
  end

  test "the published index covers the workspace registry and reproduces the measured sources" do
    records = ModelValidation.registry()
    assert Enum.sort(Map.keys(records)) == @ids
    frozen = read("model_validation_report")
    assert {:ok, _} = Catalog.validate(frozen)
    assert Map.keys(frozen["models"]) |> Enum.sort() == @ids
    assert ModelReport.markdown(frozen) == File.read!("../../docs/model_validation_report.md")

    assert {:ok, live} =
             ModelReport.Sources.generate(records, read("validation_reference_fixtures"))

    assert {:ok, _} = Catalog.validate(live)
    models = frozen["models"]
    assert models["event.access_windows"]["external_comparisons"] == 0
    [access] = models["event.access_windows.bracketed_bisection"]["evidence"]
    assert access["with"] == ~w(propagator.j2_drag event.eclipses)
    assert models["environment.earth_rotation.cio.reference_samples"]["isolated_external"] == 3
    assert models["environment.earth_rotation.cio"]["isolated_external"] == 0
    assert models["propagator.j2_drag.orekit_envelope"]["isolated_external"] == 8
    assert models["propagator.j2_drag"]["isolated_external"] == 0
    assert models["environment.earth_rotation.cio"]["composite_external"] == 5
    assert models["conjunction.collision_probability_2d"]["isolated_external"] == 2
    assert models["propagator.sgp4"]["isolated_external"] == 32
    assert models["environment.earth_rotation.teme"]["isolated_external"] == 2
    assert models["environment.frames.equinox"]["isolated_external"] == 2
    assert models["time.scales"]["isolated_external"] == 2
    assert models["geometry.wgs84_station"]["isolated_external"] == 1
    assert models["integrator.dop853"]["isolated_external"] == 1
    vallado = live["sources"]["vallado.sgp4"]

    assert vallado["artifact"]["dataset"] ==
             Orbital.Evidence.Truth.reference("standard_suite.vallado")

    cases = vallado["case_models"]

    for {prefix, expected} <- [
          {"itrf.", ~w(propagator.sgp4 environment.earth_rotation.teme)},
          {"gcrf.",
           ~w(propagator.sgp4 environment.earth_rotation.teme environment.earth_rotation.cio)}
        ] do
      rows = Enum.filter(cases, fn {id, _} -> String.starts_with?(id, prefix) end)
      assert length(rows) == 3
      assert Enum.all?(rows, fn {_, models} -> models == expected end)
    end

    for {id, source} <- live["sources"],
        String.starts_with?(id, ~w(erfa. frames. vallado. cara. geodetic.)) do
      assert %{"ref" => "standard_suite." <> _, "version" => version} = source["dataset"]
      assert version != ""
    end

    id = "erfa.environment.earth_rotation.teme"
    bad = put_in(frozen, ["sources", id, "case_models", id], ["environment.earth_rotation.cio"])
    assert {:error, _} = Catalog.validate(bad)

    assert {:error, _} =
             Catalog.validate(
               put_in(
                 frozen,
                 ["sources", id, "dataset", "ref"],
                 "standard_suite.erfa@sha256:" <> String.duplicate("0", 64)
               )
             )

    other = frozen["sources"]["vallado.sgp4"]["dataset"]

    swapped =
      frozen
      |> put_in(["sources", id, "dataset"], other)
      |> put_in(["sources", id, "artifact", "dataset"], other)

    assert {:error, _} = Catalog.validate(swapped)

    assert {:error, _} =
             Catalog.validate(
               put_in(frozen, ["models", "propagator.sgp4", "claim", "datasets"], [])
             )

    assert {:error, _} =
             Catalog.validate(put_in(frozen, ["sources", id, "dataset", "version"], "2"))

    summary = live["sources"][access["source"]]["artifact"]
    assert summary["check_count"] == 6524
    assert summary["groups"]["state.*.position_m"]["count"] == 2161
    assert summary["groups"]["state.*.position_m"]["max_error"] < 0.01
    refute ModelReport.FixtureSummary.valid?(Map.update!(summary, "check_count", &(&1 + 1)))
    compare(live, frozen)
  end

  test "failure and missing external evidence are visible independently of the declared level" do
    records = Map.take(ModelValidation.registry(), ["propagator.two_body"])
    [{id, claim}] = Map.to_list(records)

    {:ok, r} =
      ModelReport.build(%{id => Map.put(claim, "validation_level", "validated")}, %{}, %{})

    assert r["status"] == "fail"
    assert r["models"][id]["evidence_status"] == "no_evidence"
    report = Enum.find(read("validation_reference_fixtures")["reports"], &(&1["model_id"] == id))
    observations = Map.new(report["checks"], &{&1["field"], &1["observed"]})

    {:ok, artifact} =
      Orbital.Evidence.verify_reference_fixture(
        report["fixture_id"],
        Map.update!(observations, "final_epoch_s", &(&1 + 1))
      )

    sources = %{"fixture" => %{"kind" => "curated", "scope" => "test", "artifact" => artifact}}
    links = %{"fixture" => %{report["fixture_id"] => [id]}}
    assert {:ok, r} = ModelReport.build(records, sources, links)
    assert r["status"] == "fail"
    assert r["models"][id]["evidence_status"] == "fail"
    assert {:ok, _} = Catalog.validate(r)

    assert {:error, _} =
             Catalog.validate(
               put_in(r, ["sources", "fixture", "artifact_sha256"], String.duplicate("0", 64))
             )

    assert {:error, _} = ModelReport.build(records, sources, %{"fixture" => %{"unknown" => [id]}})

    assert {:error, _} =
             ModelReport.build(records, sources, %{
               "fixture" => %{report["fixture_id"] => ["unknown"]}
             })
  end

  test "study warnings stay on the exact dataset and consuming comparisons" do
    alias Orbital.Studies.{Manifest, Runner, ResultArtifact}
    alias Orbital.Astro.EarthOrientation.Series
    alias Orbital.Foundation.Epoch

    {:ok, series} =
      Series.parse(File.read!("../orbital_astro/priv/reference_data/finals2000A.daily"))

    epoch = Epoch.new!((61383 - 51544.5) * 86400, :utc)

    {:ok, m} =
      Manifest.from_map(%{
        "schema_version" => 1,
        "study_id" => "quality",
        "outputs" => ~w(trajectories access_windows eclipses ground_track_crossings),
        "ground_track_crossings" => [
          %{
            "id" => "inertial",
            "crossing" => "longitude",
            "longitude_deg" => 0,
            "frame" => "inertial"
          }
        ],
        "ground_stations" => [%{"id" => "equator", "latitude_deg" => 0, "longitude_deg" => 0}],
        "scenarios" => [
          %{
            "generator" => "circular_leo",
            "count" => 1,
            "duration_s" => 120,
            "output_step_s" => 60,
            "epoch" => Epoch.to_map(epoch)
          }
        ],
        "reference_data_policy" => %{
          "earth_orientation" => %{
            "formal_error" => %{"xp_arcsec" => %{"max" => 0.0001, "on_exceed" => "warn"}}
          }
        }
      })

    {:ok, result} = Runner.run(m.study, Keyword.put(m.run_opts, :earth_orientation, series))
    assert result.errors == []
    assumptions = ResultArtifact.build(result).assumptions
    bound = assumptions["model_validation_inputs"]
    access = bound["event.access_windows"]
    assert Enum.map(access["findings"], & &1["check"]) == ~w(predicted formal_error)
    assert Enum.map(access["inputs"], & &1["role"]) == ~w(earth_orientation leap_seconds)

    assert %{"inputs" => [%{"role" => "leap_seconds"}], "findings" => []} =
             bound["event.eclipses.conical"]

    for id <- ~w(propagator.two_body event.ground_track_crossings) do
      assert bound[id] == %{"inputs" => [], "findings" => []}
    end

    # Exercise the source API with a study's actual checks and a multi-case comparison.
    report = read("model_validation_report")
    id = "orekit.itrf_mission"
    source = report["sources"][id]
    clean = Map.drop(source, ~w(case_models artifact_sha256 input_binding_sha256))

    inputs =
      Map.new(source["case_inputs"], fn {key, rows} ->
        {key, if(rows == [], do: [], else: access["inputs"])}
      end)

    study_source = %{
      clean
      | "case_inputs" => inputs,
        "reference_data_checks" => assumptions["reference_data_checks"]
    }

    links = %{id => source["case_models"]}
    records = Map.take(ModelValidation.registry(), Enum.uniq(List.flatten(Map.values(links[id]))))
    assert {:ok, rebuilt} = ModelReport.build(records, %{id => study_source}, links)
    assert {:ok, _} = Catalog.validate(rebuilt)
    assert rebuilt["models"]["propagator.j2"]["input_warnings"] == 4
    assert rebuilt["models"]["propagator.j2"]["input_failures"] == 0

    bad = put_in(study_source, ["case_inputs", "propagation"], access["inputs"])

    assert {:error, {^id, {:error, :undeclared_case_input}}} =
             ModelReport.build(records, %{id => bad}, links)

    failed =
      update_in(study_source, ["reference_data_checks", "findings"], fn findings ->
        Enum.map(findings, fn
          %{"check" => "formal_error", "outcome" => "warn"} = finding ->
            %{finding | "outcome" => "fail"}

          finding ->
            finding
        end)
      end)

    assert {:ok, with_failures} = ModelReport.build(records, %{id => failed}, links)
    assert {:ok, _} = Catalog.validate(with_failures)
    assert with_failures["models"]["propagator.j2"]["input_failures"] == 2
    assert with_failures["models"]["propagator.j2"]["input_warnings"] == 2
    assert with_failures["status"] == rebuilt["status"]

    for {_, row} <- rebuilt["models"], link <- row["evidence"] do
      assert link["findings"] ==
               if(link["case"] == "propagation", do: [], else: access["findings"])

      assert link["status"] == "pass"
    end

    assert {:error, _} =
             ModelReport.build(
               records,
               %{id => %{study_source | "case_inputs" => clean["case_inputs"]}},
               links
             )

    for changed <- [
          put_in(rebuilt, ["sources", id, "reference_data_checks", "policy"], %{}),
          put_in(rebuilt, ["sources", id, "case_inputs", "station"], []),
          put_in(rebuilt, ["sources", id, "input_binding_sha256"], String.duplicate("0", 64))
        ] do
      assert {:error, _} = Catalog.validate(changed)
    end
  end

  defp read(name), do: File.read!("study_results/#{name}.json") |> JSON.decode!()

  # Residuals at the round-off floor can move with libm. Allow a small fraction
  # of the claimed budgets (10 µm in position, 10 nm/s in velocity). The
  # ratios use one percentage point of the bound. Status, provenance, bound
  # coefficients, and every configuration value still compare exactly.
  defp compare(%{"unit" => unit, "rms" => _} = a, b) do
    tol = %{"m" => 1.0e-5, "m/s" => 1.0e-8, "deg" => 1.0e-9}[unit]
    for k <- ~w(max rms limiting_residual), do: near(a[k], b[k], tol)
    for k <- ~w(margin max_ratio), do: near(a[k], b[k], 0.01)
    # At the noise floor several equally acceptable samples can exchange rank.
    if b["max"] > 10 * tol, do: assert(a["worst_epoch_s"] == b["worst_epoch_s"])

    if (b["limiting_residual"] || 0) > 10 * tol do
      assert a["limiting_epoch_s"] == b["limiting_epoch_s"]
      assert a["limiting_bound"] == b["limiting_bound"]
    end

    fields =
      ~w(max rms limiting_residual margin max_ratio limiting_epoch_s limiting_bound worst_epoch_s)

    assert Map.drop(a, fields) == Map.drop(b, fields)
  end

  defp compare(%{"max_error" => peak, "tolerance" => bound} = a, b) when is_number(bound) do
    near(peak, b["max_error"], bound * 0.001)
    assert Map.delete(a, "max_error") == Map.delete(b, "max_error")
  end

  # Build identity records the compiler that executed each report.
  defp compare(%{"compiler" => local, "profile" => "release"} = a, %{"compiler" => frozen} = b) do
    assert is_binary(local) and byte_size(local) > 0 and is_binary(frozen)
    assert Map.delete(a, "compiler") == Map.delete(b, "compiler")
  end

  defp compare(a, b) when is_map(a) and is_map(b) do
    assert Enum.sort(Map.keys(a)) == Enum.sort(Map.keys(b))

    for {key, v} <- a,
        key not in ~w(artifact_sha256 native_sha256 input_binding_sha256),
        do: compare(v, b[key])
  end

  defp compare(a, b) when is_list(a) and is_list(b) do
    assert length(a) == length(b)
    Enum.each(Enum.zip(a, b), fn {x, y} -> compare(x, y) end)
  end

  defp compare(a, b), do: assert(a == b)

  defp near(nil, nil, _), do: :ok
  defp near(a, b, tol), do: assert_in_delta(a, b, tol)
end
