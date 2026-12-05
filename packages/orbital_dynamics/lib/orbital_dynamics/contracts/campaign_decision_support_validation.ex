defmodule OrbitalDynamics.Contracts.CampaignDecisionSupportValidation do
  @moduledoc """
  Campaign half of the decision-support validators: `branch_comparison_report.v1` and `constraint_report.v1` check their model limits against the campaign planner and constraint producers. The generic half (`DecisionSupportValidation`) validates the optimizer and objective artifacts that lower packages produce and never reaches this module.
  """

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  alias OrbitalDynamics.Contracts.DecisionSupportValidation

  @objective_tradeoff_report "objective_tradeoff_report.v1"
  @objective_satisfaction_report "objective_satisfaction_report.v1"
  @branch_comparison_report "branch_comparison_report.v1"
  @score_term_report "score_term_report.v1"
  @constraint_report "constraint_report.v1"

  def validate_branch_comparison_report(issues, path, report) do
    issues
    |> DecisionSupportValidation.require_registered_fields(
      path,
      report,
      OrbitalDynamics.Contracts.OptimizationRegistryContracts,
      @branch_comparison_report
    )
    |> OrbitalDynamics.Contracts.BranchComparisonReportContracts.validate(path, report)
  end

  def validate_constraint_report(issues, path, report) do
    issues
    |> DecisionSupportValidation.require_registered_fields(
      path,
      report,
      OrbitalDynamics.Contracts.OptimizationRegistryContracts,
      @constraint_report
    )
    |> OrbitalDynamics.Contracts.ConstraintReportContracts.validate(path, report)
  end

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

  def validate_objective_tradeoff_report(issues, path, report) do
    issues
    |> DecisionSupportValidation.require_registered_fields(
      path,
      report,
      OrbitalDynamics.Contracts.ObjectiveAnalysisRegistryContracts,
      @objective_tradeoff_report
    )
    |> OrbitalDynamics.Contracts.CampaignObjectiveReportContracts.validate_objective_tradeoff_report(
      path,
      report
    )
  end

  def validate_objective_satisfaction_report(issues, path, report) do
    issues
    |> DecisionSupportValidation.require_registered_fields(
      path,
      report,
      OrbitalDynamics.Contracts.ObjectiveAnalysisRegistryContracts,
      @objective_satisfaction_report
    )
    |> OrbitalDynamics.Contracts.CampaignObjectiveReportContracts.validate_objective_satisfaction_report(
      path,
      report
    )
  end

  def validate_score_term_report(issues, path, report) do
    issues
    |> DecisionSupportValidation.require_registered_fields(
      path,
      report,
      OrbitalDynamics.Contracts.OptimizationRegistryContracts,
      @score_term_report
    )
    |> OrbitalDynamics.Contracts.CampaignObjectiveReportContracts.validate_score_term_report(
      path,
      report
    )
  end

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
