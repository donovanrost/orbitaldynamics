defmodule OrbitalDynamics.HandoffManifest.StrategyDecisionImport do
  @moduledoc false

  alias OrbitalDynamics.HandoffManifest.ReviewPackageImport

  alias OrbitalDynamics.HandoffManifest.JsonNormalization
  alias OrbitalDynamics.OperatorReview

  def from_approval_requirement(requirement, opts) do
    from_review_report(
      requirement,
      opts,
      &OperatorReview.from_approval_requirement/1,
      "approval_requirement.v2",
      &(&1["id"] || &1["activity_id"]),
      "approval_requirement"
    )
  end

  def from_policy_decision(decision, opts) do
    from_review_report(
      decision,
      opts,
      &OperatorReview.from_policy_decision/1,
      "policy_decision.v2",
      &(&1["id"] || &1["policy_bundle_id"]),
      "policy_decision"
    )
  end

  def from_branch_comparison_report(report, opts) do
    from_report(
      report,
      opts,
      &OperatorReview.from_branch_comparison_report/1,
      "branch_comparison_report.v1",
      "branch_comparison_report"
    )
  end

  def from_ranking_comparison_report(report, opts) do
    from_report(
      report,
      opts,
      &OperatorReview.from_ranking_comparison_report/1,
      "ranking_comparison_report.v1",
      "ranking_comparison_report"
    )
  end

  def from_score_term_report(report, opts) do
    from_report(
      report,
      opts,
      &OperatorReview.from_score_term_report/1,
      "score_term_report.v1",
      "score_term_report"
    )
  end

  def from_objective_tradeoff_report(report, opts) do
    from_report(
      report,
      opts,
      &OperatorReview.from_objective_tradeoff_report/1,
      "objective_tradeoff_report.v1",
      "objective_tradeoff_report"
    )
  end

  def from_pareto_frontier_report(report, opts) do
    from_report(
      report,
      opts,
      &OperatorReview.from_pareto_frontier_report/1,
      "pareto_frontier_report.v1",
      "pareto_frontier_report"
    )
  end

  defp from_report(report, opts, review, source_type, fallback) do
    from_review_report(
      report,
      opts,
      review,
      source_type,
      &(&1["id"] || &1["source"]),
      fallback
    )
  end

  defp from_review_report(
         artifact,
         opts,
         review,
         source_type,
         source_id,
         fallback
       ) do
    artifact = JsonNormalization.stringify_keys(artifact)
    selected_source_id = Keyword.get(opts, :source_artifact_id, source_id.(artifact))

    ReviewPackageImport.from_review_report(
      review.(artifact),
      opts,
      source_type,
      selected_source_id || fallback
    )
  end
end
