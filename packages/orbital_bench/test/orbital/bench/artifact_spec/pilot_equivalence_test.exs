defmodule Orbital.Bench.ArtifactSpec.PilotEquivalenceTest do
  @moduledoc """
  Equivalence of the three C2 pilot specs with the hand-written contracts they replaced.

  * The derived JSON Schema equals the checked-in `schemas/<name>.schema.json`.
  * The spec validator agrees with the recorded outcomes of the old validator
    (`test/fixtures/equivalence/<name>.json`) on every real artifact in `study_results/`
    and on a generated mutation corpus. Tightening (the spec rejects a mutation the old
    validator accepted) is allowed for mutations, never for real artifacts. Every other kind
    of difference is a failure; message, cascade and path-refinement differences are
    informational. See `refactor/SPEC_GUIDE.md`.
  """

  use ExUnit.Case, async: true

  alias Orbital.Artifact.Spec.Equivalence

  alias Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec,
    as: ContactAllocationReportSpec

  alias Orbital.Campaign.Contracts.CampaignPlanSpec

  import Orbital.Artifact.TestHelpers

  @fixtures Path.expand("../../../fixtures/equivalence", __DIR__)
  @study_results Path.expand("../../../../study_results", __DIR__)
  @schemas Path.expand("../../../../schemas", __DIR__)

  # Mutation corpora only: tightening is a declared consequence of deriving the validator from
  # the schema the artifact already advertised.
  @allow [{:new_stricter, ~r/^(?!base:)/}]

  defp campaign_plan?(map),
    do: map["planner"] == "campaign_planner.v1" and is_list(map["ranked_timelines"])

  defp pilots do
    [
      {"contact_allocation_report.v2", ContactAllocationReportSpec,
       Equivalence.find_artifacts(
         @study_results,
         &Equivalence.matches?(&1, ContactAllocationReportSpec)
       )},
      {"campaign_plan.v2", CampaignPlanSpec,
       Equivalence.find_artifacts(@study_results, &campaign_plan?/1)}
    ]
  end

  # The accepted-state specs (and their validator equivalence) live in orbital_orbit_data.
  for name <-
        ~w(accepted_planning_state.v1 spacecraft_state_estimate.v1 maneuver_execution_delta.v1
                 contact_allocation_report.v2 campaign_plan.v2
                 resource_filter_report.v2 resource_filter_summary.v2
                 resource_projection_flow_summary.v2 resource_projection_report.v2
                 resource_state_trace.v1 resource_summary.v1 subsystem_model_capability.v1) do
    test "#{name}: derived schema equals the checked-in schema file" do
      name = unquote(name)
      {:ok, derived} = Orbital.Artifact.JsonExport.json_schema(name)
      expected = @schemas |> Path.join("#{name}.schema.json") |> File.read!() |> JSON.decode!()

      assert Equivalence.schema_diff(expected, derived |> JSON.encode!() |> JSON.decode!()) == []
    end
  end

  for name <- ~w(contact_allocation_report.v2 campaign_plan.v2) do
    test "#{name}: the aggregate catalogue agrees with the spec itself" do
      name = unquote(name)
      {^name, spec, artifacts} = Enum.find(pilots(), &(elem(&1, 0) == name))
      assert artifacts != []

      # Some study fixtures are deliberately malformed; the resolver must agree either way.
      for artifact <- artifacts do
        assert valid_artifact?(artifact, contract: name) == (spec.issues(artifact, "$") == [])
      end

      assert Enum.any?(artifacts, &valid_artifact?(&1, contract: name))
      assert_valid_artifact(Enum.find(artifacts, &valid_artifact?(&1, contract: name)))
    end

    test "#{name}: validator agrees with the recorded old validator" do
      name = unquote(name)
      {^name, spec, artifacts} = Enum.find(pilots(), &(elem(&1, 0) == name))
      assert artifacts != []

      corpus = Equivalence.corpus(spec, artifacts)
      new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
      old = @fixtures |> Path.join("#{name}.json") |> Equivalence.read_snapshot!()

      report = Equivalence.compare(old, new, allow: @allow)

      assert report.unexpected == [], inspect(Enum.take(report.unexpected, 5), limit: 8)
      assert report.total > length(artifacts)

      for {label, outcome} <- new, String.starts_with?(label, "base:") do
        assert outcome["accept"],
               "real artifact #{label} must stay valid: #{inspect(outcome["issues"])}"
      end
    end
  end
end
