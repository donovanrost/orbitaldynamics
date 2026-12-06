defmodule Orbital.Resources.ResourceContractsEquivalenceTest do
  @moduledoc """
  Contract tests of the resource and subsystem-model specs, in their producer package.

  * Real artifacts validate through the aggregate catalogue.
  * Each spec validator agrees with the recorded outcomes of the hand-written validator it
    replaced (C2 equivalence harness, see `refactor/SPEC_GUIDE.md`). Tightening (the spec
    rejects a mutation the old validator accepted) is allowed for mutations, never for the
    real artifacts the corpus starts from.

  Fixtures: `test/fixtures/study_results/resource_artifacts.json` holds the sampled base
  artifacts per contract, `test/fixtures/equivalence/<contract>.json` the old outcomes
  (`refactor/scripts/C5d/record_snapshot.exs`).
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Equivalence

  @fixtures Path.expand("../../fixtures", __DIR__)
  @allow [{:new_stricter, ~r/^(?!base:)/}]

  @specs [
    {"resource_filter_report.v2", Orbital.Resources.ResourceFilter.ReportSpec},
    {"resource_filter_summary.v2", Orbital.Resources.ResourceFilter.SummarySpec},
    {"resource_projection_flow_summary.v2", Orbital.Resources.ResourceProjection.FlowSummarySpec},
    {"resource_projection_report.v2", Orbital.Resources.ResourceProjection.ReportSpec},
    {"resource_state_trace.v1", Orbital.Resources.ResourceStateTrace.TraceSpec},
    {"resource_summary.v1", Orbital.Resources.ResourceSummary.ReportSpec},
    {"subsystem_model_capability.v1", Orbital.Resources.SubsystemModel.CapabilitySpec}
  ]

  defp bases(name) do
    @fixtures
    |> Path.join("study_results/resource_artifacts.json")
    |> File.read!()
    |> JSON.decode!()
    |> Map.fetch!(name)
  end

  for {name, spec} <- @specs do
    test "#{name}: the catalogue resolves the spec and agrees with it" do
      name = unquote(name)
      spec = unquote(spec)

      assert spec.contracts()[name]["spec_module"] == spec
      assert {:ok, ^spec, _contract} = Orbital.Artifact.Catalog.fetch(name)

      for artifact <- bases(name) do
        assert valid_artifact?(artifact, contract: name) == (spec.issues(artifact, "$") == [])
      end

      # Some base artifacts are deliberately malformed fixtures; at least one real one is valid.
      assert Enum.any?(bases(name), &valid_artifact?(&1, contract: name))
    end

    test "#{name}: validator agrees with the recorded hand-written validator" do
      name = unquote(name)
      spec = unquote(spec)

      corpus = Equivalence.corpus(spec, bases(name))
      new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
      old = @fixtures |> Path.join("equivalence/#{name}.json") |> Equivalence.read_snapshot!()
      report = Equivalence.compare(old, new, allow: @allow)

      assert report.unexpected == [], inspect(Enum.take(report.unexpected, 5), limit: 8)
      assert report.total > length(bases(name))

      for {label, outcome} <- new, String.starts_with?(label, "base:") do
        assert outcome["accept"] == old[label]["accept"],
               "base artifact #{label} changed verdict: #{inspect(outcome["issues"])}"
      end
    end
  end

  test "subsystem model capability: the exported known-limit conditions equal the producer's" do
    conditions =
      Orbital.Resources.SubsystemModel.CapabilitySpec.__spec__().schema_keywords["allOf"]

    expected =
      for %{"id" => id, "known_limits" => limits} <-
            Orbital.Resources.SubsystemModel.capabilities() do
        {id, limits}
      end

    assert expected ==
             for(
               %{"if" => %{"properties" => %{"id" => %{"const" => id}}}, "then" => then} <-
                 conditions,
               do: {id, then["properties"]["known_limits"]["const"]}
             )
  end

  test "a drifted built-in subsystem capability is rejected" do
    [record | _] = Orbital.Resources.SubsystemModel.capabilities()
    assert valid_artifact?(record, contract: "subsystem_model_capability.v1")

    refute valid_artifact?(Map.put(record, "known_limits", ["something_else"]),
             contract: "subsystem_model_capability.v1"
           )
  end
end
