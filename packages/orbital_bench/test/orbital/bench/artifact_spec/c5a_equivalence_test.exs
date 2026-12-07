defmodule Orbital.Bench.ArtifactSpec.C5aEquivalenceTest do
  @moduledoc """
  Spec validators of the artifacts whose producer lives in orbital_dynamics against the recorded
  outcomes of the hand-written validators they replaced (C5a). Base artifacts are the real ones
  under `study_results/` (the same selection `refactor/scripts/C5a/record.exs` used); the corpus
  adds generated mutations. Tightening is allowed for mutations only, and every base artifact
  keeps the verdict the old validator gave. See `refactor/SPEC_GUIDE.md`.
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Equivalence

  @fixtures Path.expand("../../../fixtures/equivalence", __DIR__)
  @study_results Path.expand("../../../../study_results", __DIR__)
  @allow [{:new_stricter, ~r/^(?!base:)/}]

  @specs [
    {"manifest_field_reference.v1", Orbital.Studies.Manifest.FieldReferenceSpec},
    {"study_benchmark.v1", Orbital.Bench.Benchmark.Study.ReportSpec},
    {"schema_validation_report.v1", Orbital.Assurance.Validation.SchemaValidationReportSpec},
    {"schema_validation_batch_report.v1",
     Orbital.Assurance.Validation.SchemaValidationBatchReportSpec},
    {"schema_migration_report.v1", Orbital.Assurance.Validation.SchemaMigrationReportSpec},
    {"validation_reference_fixture_report.v1",
     Orbital.Assurance.Validation.ReferenceFixtureReportSpec},
    {"validation_reference_report.v1", Orbital.Assurance.Validation.ReferenceReportSpec},
    {"validation_check.v1", Orbital.Assurance.Validation.ReferenceCheckSpec}
  ]

  defp read_json!(file), do: @study_results |> Path.join(file) |> File.read!() |> JSON.decode!()

  # Maps that carry the contract name and most of its required fields; registry rows that only
  # name the contract do not.
  defp find(name, spec) do
    required = for %{required: true, name: field} <- spec.__spec__().fields, do: field

    Equivalence.find_artifacts(@study_results, fn
      %{"schema_contract" => ^name} = map ->
        Enum.count(required, &Map.has_key?(map, &1)) * 2 >= length(required)

      _other ->
        false
    end)
  end

  defp bases("manifest_field_reference.v1", _spec),
    do: [read_json!("manifest_field_reference.json")]

  defp bases("study_benchmark.v1", _spec),
    do: Enum.map(["study_benchmark.json", "nx_study_benchmark.json"], &read_json!/1)

  defp bases("validation_check.v1", _spec) do
    "validation_reference_report.v1"
    |> find(Orbital.Assurance.Validation.ReferenceReportSpec)
    |> Enum.flat_map(& &1["checks"])
    |> Enum.map(&Map.put(&1, "schema_contract", "validation_check.v1"))
    |> Enum.uniq()
  end

  defp bases(name, spec), do: find(name, spec)

  for {name, spec} <- @specs do
    test "#{name}: validator agrees with the recorded old validator" do
      name = unquote(name)
      spec = unquote(spec)
      artifacts = bases(name, spec)
      assert artifacts != []

      corpus = Equivalence.corpus(spec, artifacts)
      new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
      old = @fixtures |> Path.join("#{name}.json") |> Equivalence.read_snapshot!()
      report = Equivalence.compare(old, new, allow: @allow)

      assert report.unexpected == [], inspect(Enum.take(report.unexpected, 5), limit: 8)
      assert report.total > min(length(artifacts), 5)

      for {label, outcome} <- new, String.starts_with?(label, "base:") do
        assert outcome["accept"] == old[label]["accept"],
               "base artifact #{label} changed verdict: #{inspect(outcome["issues"])}"
      end
    end

    test "#{name}: real artifacts validate through the catalogue" do
      name = unquote(name)
      spec = unquote(spec)
      valid = Enum.filter(bases(name, spec), &(spec.issues(&1, "$") == []))
      assert valid != []
      for artifact <- valid, do: assert_valid_artifact(artifact, contract: name)
    end
  end
end
