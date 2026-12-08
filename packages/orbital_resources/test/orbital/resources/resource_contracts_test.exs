defmodule Orbital.Resources.ResourceContractsTest do
  @moduledoc """
  Contract tests of the resource and subsystem-model specs, in their producer package.

  * Real artifacts validate through the aggregate catalogue.
  * Every single-field breakage of a real artifact is rejected
    (`Orbital.Artifact.Spec.Mutations`).

  Fixtures: `test/fixtures/study_results/resource_artifacts.json` holds the sampled real
  artifacts per contract.
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Mutations

  @fixtures Path.expand("../../fixtures", __DIR__)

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

    test "#{name}: every single-field breakage of a real artifact is rejected" do
      spec = unquote(spec)
      result = Mutations.check(spec, bases(unquote(name)))
      assert result.survivors == [], inspect(Enum.take(result.survivors, 5), limit: 8)
      assert result.base != :none
      assert result.total > 0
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
