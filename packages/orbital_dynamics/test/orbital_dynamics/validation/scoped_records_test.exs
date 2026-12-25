defmodule OrbitalDynamics.ScopedRecordsTest do
  use ExUnit.Case, async: true

  alias Orbital.Artifact.Catalog
  alias Orbital.Assurance.ModelValidation.Scope
  alias Orbital.Astro.Environment.ExponentialAtmosphereProvider, as: Atmosphere
  alias Orbital.Astro.Propagators.J2Drag
  alias Orbital.Evidence.ExternalTruth.OrekitJ2DragEnvelope, as: Envelope
  alias Orbital.Evidence.ModelReport
  alias OrbitalDynamics.Validation

  @base "propagator.j2_drag"
  @drag @base <> ".orekit_envelope"
  @cio "environment.earth_rotation.cio"
  @samples @cio <> ".reference_samples"

  defmodule CopyProvider do
    defdelegate capabilities(), to: Atmosphere
    defdelegate configured_capability(opts), to: Atmosphere
    defdelegate fetch(kind, opts), to: Atmosphere
  end

  defmodule AdditionalClaim do
    def records, do: [%{"id" => "other.sample", "refines" => "propagator.j2_drag"}]
  end

  test "duplicate refinements are rejected in either provider order" do
    providers = [AdditionalClaim, Orbital.Astro.Propagators.ValidationRecords]

    for order <- [providers, Enum.reverse(providers)] do
      assert_raise ArgumentError, "multiple validation refinements for propagator.j2_drag", fn ->
        Orbital.Assurance.ModelValidation.Registry.result_set_context(order)
      end
    end
  end

  defp propagate(c, provider \\ Atmosphere) do
    {scenario, opts} = Envelope.scenario_and_atmosphere(c)

    {:ok, trajectory} =
      J2Drag.propagate(scenario,
        max_step_s: c["integrator_step_s"],
        atmosphere_provider: {provider, opts},
        atmosphere_source_revision: "exponential-reference.v1"
      )

    %{trajectory: trajectory}
  end

  defp result(rows),
    do: %{
      trajectory_results: rows,
      errors: [],
      assumptions: %{propagator: J2Drag, outputs: [:trajectories]}
    }

  test "a study archives the selected claim and falls back if one scenario changes" do
    {:ok, [c | _]} = Envelope.cases()
    {scenario, opts} = Envelope.scenario_and_atmosphere(c)
    other = %{scenario | id: "short", duration_s: 1800.0}

    for {scenarios, expected} <- [{[scenario], @drag}, {[scenario, other], @base}] do
      study =
        Orbital.Studies.Study.new!("sample", scenarios,
          propagator: J2Drag,
          propagator_opts: [
            max_step_s: c["integrator_step_s"],
            atmosphere_provider: {Atmosphere, opts}
          ]
        )

      assert {:ok, result} = Orbital.Studies.Runner.run(study)
      assert result.errors == []

      assert [%{"id" => ^expected}] =
               Orbital.Studies.ResultArtifact.build(result).assumptions["model_validation"]
    end
  end

  test "only complete studies on the exact grids select the validated claim" do
    {:ok, cases} = Envelope.cases()
    rows = Enum.map(cases, &propagate/1)
    assert length(rows) == 8

    assert [%{record: %{"id" => @drag}, decisions: decisions}] =
             Validation.result_set_decisions(result(rows))

    assert decisions == Enum.map(cases, &{:covered, &1["id"]})
    records = Validation.records_for_result_set(result(rows))
    report = Validation.model_acceptance_report(records, intended_use: :operational_import)
    assert report["status"] == "accepted_for_use"
    assert {:ok, _} = Catalog.validate(report)

    [c | _] = cases
    [row | _] = rows

    bad =
      for {key, value} <- [
            max_step_s: 60,
            duration_s: 90000,
            duration_s: 86400,
            duration_s: 1800,
            drag_area_m2: 6,
            backend: :nx,
            atmosphere_provider_id: "msis"
          ] do
        put_in(row, [:trajectory, Access.key!(:assumptions), key], value)
      end

    a = row.trajectory.assumptions
    [initial | rest] = row.trajectory.states

    for other <-
          bad ++
            [
              propagate(c, CopyProvider),
              propagate(%{c | "output_step_s" => 75.0}),
              %{
                trajectory: %{
                  row.trajectory
                  | states: [%{initial | position_km: {7278.1363, 0.0, 0.0}} | rest]
                }
              },
              %{trajectory: %{row.trajectory | assumptions: Map.delete(a, :j2)}},
              put_in(
                row,
                [
                  :trajectory,
                  Access.key!(:assumptions),
                  :atmosphere_provider,
                  :parameters,
                  "reference_density_kg_m3"
                ],
                3.0e-11
              )
            ] do
      mixed = result([row, other])

      assert [%{record: %{"id" => @base}, decisions: [{:covered, _}, {:outside, [_ | _]}]}] =
               Validation.result_set_decisions(mixed)

      [base] = Validation.records_for_result_set(result([other]))
      assert base["validation_level"] == "educational"

      assert Validation.model_acceptance_report(base, intended_use: :analysis)["status"] ==
               "review_required"

      assert Validation.model_acceptance_report(base, intended_use: :operational_import)["status"] ==
               "blocked"
    end

    for incomplete <- [result([]), %{result(rows) | errors: [:failed]}, result([%{}])] do
      assert [%{"id" => @base}] = Validation.records_for_result_set(incomplete)
    end
  end

  test "CIO sample coverage requires the original states, epochs and EOP" do
    {:ok, claim} = Validation.record(@samples)
    [py, orekit] = claim["scope"]["regions"]

    for {region, changes} <- [
          {py, %{"utc_j2000_s" => 800_000_001, "lod_s" => 0, "gcrf_position_km" => [1, 2, 3]}},
          {orekit,
           %{
             "epoch_utc" => "2024-04-13T12:00:00",
             "eop_sha256" => "changed",
             "eme2000_reference_output_sha256" => "changed"
           }}
        ] do
      p = region["parameters"]
      assert Scope.coverage(claim, p) == {:covered, region["id"]}

      for {key, value} <- changes do
        assert {:outside, _} = Scope.coverage(claim, Map.put(p, key, value))
        assert {:outside, _} = Scope.coverage(claim, Map.delete(p, key))
      end

      assert {:outside, _} = Scope.coverage(claim, Map.put(p, "extra", true))
    end

    assert Validation.model_acceptance_report(@cio, intended_use: :operational_import)["status"] ==
             "review_required"
  end

  test "registered claims cannot be widened or promoted by editing a raw map" do
    for id <- [@base, @drag, @cio, @samples] do
      {:ok, claim} = Validation.record(id)
      claim = Map.put(claim, "schema_contract", "validation_record.v1")
      assert {:ok, _} = Catalog.validate(claim, contract: "validation_record.v1")

      for forged <- [
            Map.put(claim, "validation_level", "validated"),
            Map.put(claim, "tolerances", %{"x" => 1}),
            Map.put(claim, "covered_regime", "everywhere"),
            Map.drop(claim, ~w(scope refines)),
            Map.put(claim, "scope", %{"regions" => []})
          ],
          forged != claim do
        assert {:error, _} = Catalog.validate(forged, contract: "validation_record.v1")
        assert Validation.model_acceptance_report(forged)["status"] == "blocked"
      end
    end
  end

  test "the report requires isolated passing evidence with matching inputs and limits" do
    report = File.read!("study_results/model_validation_report.json") |> JSON.decode!()
    source = "orekit.j2_drag_envelope"
    entry = report["sources"][source]
    links = entry["case_models"]
    sources = %{source => Map.drop(entry, ~w(case_models artifact_sha256))}
    claim = report["models"][@drag]["claim"]
    [first, second | _] = claim["scope"]["regions"]

    build = fn record, assignments ->
      ModelReport.build(%{@drag => record}, sources, %{source => assignments})
    end

    assert {:ok, %{"status" => "pass"}} = build.(claim, links)

    for changed <- [
          Map.put(first, "evidence", second["evidence"]),
          put_in(first, ["evidence", Access.at(0), "case"], "missing"),
          put_in(first, ["parameters", "duration_s"], 500),
          put_in(first, ["tolerances", "position_component_m"], 1)
        ] do
      assert {:ok, %{"status" => "fail"}} =
               build.(put_in(claim, ["scope", "regions", Access.at(0)], changed), links)
    end

    assert {:error, _} = build.(Map.put(claim, "datasets", []), links)
    composite = Map.put(links, first["id"], [@drag, "other"])

    assert {:ok, %{"status" => "fail"}} =
             ModelReport.build(
               %{@drag => claim, "other" => %{"datasets" => claim["datasets"]}},
               sources,
               %{source => composite}
             )

    swapped =
      claim
      |> put_in(["scope", "regions", Access.at(0), "evidence"], second["evidence"])
      |> put_in(["scope", "regions", Access.at(1), "evidence"], first["evidence"])

    assert {:ok, %{"status" => "fail"}} = build.(swapped, links)

    {:ok, observations} = Envelope.observations()

    changed_cd =
      put_in(
        observations,
        [:cases, Access.at(0), :parameters, "spacecraft_drag_coefficient"],
        2.1
      )

    id = first["id"]

    assert {:error, {^id, :generator_input_mismatch}} =
             Envelope.trajectory_comparison(observations: changed_cd)

    wrong =
      update_in(
        observations,
        [:cases, Access.at(0), :states, Access.at(1), :position_m, Access.at(0)],
        &(&1 + 0.02)
      )

    assert {:error, %{"status" => "fail"} = failed} =
             Envelope.trajectory_comparison(observations: wrong)

    assert {:ok, %{"status" => "fail"}} =
             ModelReport.build(
               %{@drag => claim},
               put_in(sources, [source, "artifact"], failed),
               %{source => links}
             )
  end
end
