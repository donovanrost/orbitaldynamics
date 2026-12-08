defmodule Orbital.Governance.GovernanceArtifactSpecsTest do
  @moduledoc """
  Contract tests of the governance specs (C5b, split by F7),
  in their producer package.

  * Real artifacts validate through the aggregate catalogue (`assert_valid_artifact/2`).
  * Every single-field breakage of a real artifact is rejected
    (`Orbital.Artifact.Spec.Mutations`).

  Real artifacts: `test/fixtures/base_artifacts/<contract>.json` (an evenly spaced sample of
  the study results).
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Mutations

  @fixtures Path.expand("../../fixtures", __DIR__)

  @specs %{
    "approval_requirement.v2" => Orbital.Governance.Policy.ApprovalRequirementSpec,
    "authority_context.v1" => Orbital.Governance.AuthorityContext.ContextSpec,
    "maneuver_recommendation.v1" => Orbital.Governance.ManeuverReview.RecommendationSpec,
    "maneuver_review_report.v2" => Orbital.Governance.ManeuverReview.ReportSpec,
    "policy_decision.v2" => Orbital.Governance.Policy.PolicyDecisionSpec
  }

  defp base_artifacts(name),
    do: @fixtures |> Path.join("base_artifacts/#{name}.json") |> File.read!() |> JSON.decode!()

  for {name, spec} <- @specs do
    test "#{name}: real artifacts validate through the catalogue and the spec" do
      name = unquote(name)
      spec = unquote(spec)
      artifacts = base_artifacts(name)
      assert Enum.any?(artifacts, &(spec.issues(&1, "$") == []))

      # Some study fixtures are deliberately malformed; the resolver must agree either way.
      for artifact <- artifacts do
        assert valid_artifact?(artifact, contract: name) == (spec.issues(artifact, "$") == [])
      end
    end

    test "#{name}: every single-field breakage of a real artifact is rejected" do
      spec = unquote(spec)
      result = Mutations.check(spec, base_artifacts(unquote(name)))
      assert result.survivors == [], inspect(Enum.take(result.survivors, 5), limit: 8)
      assert result.base != :none
      assert result.total > 0
    end
  end
end
