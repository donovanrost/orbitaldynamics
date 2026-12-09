defmodule OrbitalDynamics.ModelValidationReportTest do
  use ExUnit.Case, async: true
  alias Orbital.Artifact.Catalog
  alias Orbital.Assurance.ModelValidation
  alias Orbital.Evidence.ModelReport

  @ids ~w(environment.earth_rotation.cio event.access_windows event.access_windows.bracketed_bisection event.eclipses event.ground_track_crossings event.target_visibility force_model.atmospheric_drag geometry.wgs84_station orbit_data.ccsds_oem_kvn orbit_data.ccsds_opm_kvn orbit_data.simple_json orbit_data.tle_metadata propagator.j2 propagator.j2_drag propagator.two_body propagator.two_body_drag propagator.two_body_nx)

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
    checks = List.update_at(report["checks"], 0, &Map.put(&1, "status", "fail"))

    artifact = %{
      report
      | "checks" => checks,
        "status_counts" => Enum.frequencies_by(checks, & &1["status"]),
        "status" => "fail"
    }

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

  defp read(name), do: File.read!("study_results/#{name}.json") |> JSON.decode!()

  defp compare(a, b) when is_map(a) and is_map(b) do
    assert Enum.sort(Map.keys(a)) == Enum.sort(Map.keys(b))
    for {key, v} <- a, key != "artifact_sha256", do: compare(v, b[key])
  end

  defp compare(a, b) when is_list(a) and is_list(b) do
    assert length(a) == length(b)
    Enum.each(Enum.zip(a, b), fn {x, y} -> compare(x, y) end)
  end

  defp compare(a, b) when is_float(a) and is_number(b),
    do: assert_in_delta(a, b, 1.0e-8 + abs(b) * 1.0e-9)

  defp compare(a, b), do: assert(a == b)
end
