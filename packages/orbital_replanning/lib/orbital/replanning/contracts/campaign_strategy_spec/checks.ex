defmodule Orbital.Replanning.Contracts.CampaignStrategySpec.Checks do
  @moduledoc """
  Cross-field and replay checks of `campaign_strategy.v4`: boundary and propagation rules,
  operational feedback, every branch and the recommendation. The embedded review package and
  comparison reports are `contract/1` fields of the spec.
  """

  import Orbital.Artifact.CollectionValidation,
    only: [sanitize_list_field: 4, validate_rows: 4]

  import Orbital.Artifact.PrimitiveValidation,
    only: [require_nested: 4]

  import Orbital.Artifact.StableIdValidation, only: [validate_stable_ids: 4]

  def validate(issues, artifact) do
    {issues, artifact} = sanitize_strategy_collections(issues, artifact)

    issues
    |> Orbital.Replanning.Contracts.StrategyRecommendationEligibilityContracts.validate(artifact)
    |> Orbital.Governance.AuthorityContext.ContextSpec.Checks.validate_campaign_boundary(
      "$",
      artifact
    )
    |> Orbital.Campaign.Contracts.OperationalFeedbackContracts.validate(
      "$",
      Map.get(artifact, "operational_feedback")
    )
    |> validate_rows(
      "$.branches",
      Map.get(artifact, "branches", []),
      &Orbital.Replanning.StrategyBranchSpec.Checks.validate/3
    )
    |> Orbital.Replanning.StrategyRecommendationSpec.Checks.validate(
      "$.recommendation",
      Map.get(artifact, "recommendation", %{})
    )
    |> require_nested(
      "$.strategy_metadata",
      Map.get(artifact, "strategy_metadata", %{}),
      ["strategy_id", "branch_count", "baseline_branch_id", "scheduler_handoff_integration"]
    )
    |> validate_stable_ids(
      "$.strategy_metadata",
      Map.get(artifact, "strategy_metadata", %{}),
      ["strategy_id", "baseline_branch_id"]
    )
    |> Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.validate(artifact)
    |> Orbital.Governance.AuthorityContext.ContextSpec.Checks.validate_strategy_propagation(
      artifact
    )
  end

  defp sanitize_strategy_collections(issues, artifact) do
    {issues, artifact} = sanitize_list_field(issues, "$", artifact, "branches")

    [
      {"operator_review_package", "$.operator_review_package"},
      {"scheduler_handoff_manifest", "$.scheduler_handoff_manifest"},
      {"branch_comparison_report", "$.branch_comparison_report"}
    ]
    |> Enum.reduce({issues, artifact}, fn {field, path}, {acc, current_artifact} ->
      case Map.get(current_artifact, field) do
        %{} = container ->
          {acc, container} = sanitize_list_field(acc, path, container, "rows")
          {acc, Map.put(current_artifact, field, container)}

        _container ->
          {acc, current_artifact}
      end
    end)
  end
end
