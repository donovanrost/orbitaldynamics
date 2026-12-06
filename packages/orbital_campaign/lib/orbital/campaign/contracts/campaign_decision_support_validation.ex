defmodule Orbital.Campaign.Contracts.CampaignDecisionSupportValidation do
  @moduledoc """
  Campaign half of the decision-support validators: `branch_comparison_report.v1` and `constraint_report.v1` check their model limits against the campaign planner and constraint producers. The generic half (`DecisionSupportValidation`) validates the optimizer and objective artifacts that lower packages produce and never reaches this module.
  """

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  alias Orbital.Campaign.Contracts.DecisionSupportValidation

  def validate_branch_comparison_report(issues, path, report),
    do:
      Orbital.Artifact.Catalog.validate_embedded(
        issues,
        path,
        "branch_comparison_report.v1",
        report
      )

  def validate_constraint_report(issues, path, report),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, "constraint_report.v1", report)

  def validate_optional_constraint_report(issues, report),
    do:
      DecisionSupportValidation.validate_optional_report(
        issues,
        report,
        "$.constraint_report",
        &validate_constraint_report([], "$", &1)
      )

  def validate_optional_constraint_report_at(issues, path, report),
    do:
      DecisionSupportValidation.validate_optional_report(
        issues,
        report,
        path,
        &validate_constraint_report([], path, &1)
      )

  def validate_optional_branch_comparison_report(issues, report),
    do:
      validate_optional_branch_comparison_report(
        issues,
        report,
        &validate_branch_comparison_report([], "$", &1)
      )

  def validate_optional_branch_comparison_report(issues, nil, _validate_contract), do: issues

  def validate_optional_branch_comparison_report(issues, %{} = report, validate_contract),
    do: validate_contract.(report) ++ issues

  def validate_optional_branch_comparison_report(issues, _report, _validate_contract),
    do: [error("$.branch_comparison_report", "must be an object") | issues]

  def validate_objective_tradeoff_report(issues, path, report),
    do:
      Orbital.Artifact.Catalog.validate_embedded(
        issues,
        path,
        "objective_tradeoff_report.v1",
        report
      )

  def validate_objective_satisfaction_report(issues, path, report),
    do:
      Orbital.Artifact.Catalog.validate_embedded(
        issues,
        path,
        "objective_satisfaction_report.v1",
        report
      )

  def validate_score_term_report(issues, path, report),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, "score_term_report.v1", report)

  def validate_optional_objective_tradeoff_report(issues, report),
    do:
      validate_optional_objective_tradeoff_report(
        issues,
        report,
        &validate_objective_tradeoff_report([], "$", &1)
      )

  def validate_optional_objective_tradeoff_report(issues, report, validate_contract),
    do:
      DecisionSupportValidation.validate_optional_report(
        issues,
        report,
        "$.objective_tradeoff_report",
        validate_contract
      )

  def validate_optional_objective_tradeoff_report_at(issues, path, report),
    do:
      DecisionSupportValidation.validate_optional_report(
        issues,
        report,
        path,
        &validate_objective_tradeoff_report([], path, &1)
      )

  def validate_optional_objective_satisfaction_report(issues, report),
    do:
      validate_optional_objective_satisfaction_report(
        issues,
        report,
        &validate_objective_satisfaction_report([], "$", &1)
      )

  def validate_optional_objective_satisfaction_report(issues, report, validate_contract),
    do:
      DecisionSupportValidation.validate_optional_report(
        issues,
        report,
        "$.objective_satisfaction_report",
        validate_contract
      )

  def validate_optional_objective_satisfaction_report_at(issues, path, report),
    do:
      DecisionSupportValidation.validate_optional_report(
        issues,
        report,
        path,
        &validate_objective_satisfaction_report([], path, &1)
      )

  def validate_optional_score_term_report(issues, report),
    do:
      validate_optional_score_term_report(
        issues,
        report,
        &validate_score_term_report([], "$", &1)
      )

  def validate_optional_score_term_report(issues, nil, _validate_contract), do: issues

  def validate_optional_score_term_report(issues, %{} = report, validate_contract),
    do: validate_contract.(report) ++ issues

  def validate_optional_score_term_report(issues, _report, _validate_contract),
    do: [error("$.score_term_report", "must be an object") | issues]

  def validate_optional_score_term_report_at(issues, path, report),
    do:
      DecisionSupportValidation.validate_optional_report(
        issues,
        report,
        path,
        &validate_score_term_report([], path, &1)
      )
end
