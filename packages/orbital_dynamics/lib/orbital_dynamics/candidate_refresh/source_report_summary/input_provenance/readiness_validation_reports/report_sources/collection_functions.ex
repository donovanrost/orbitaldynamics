defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.ReadinessValidationReports.ReportSources.CollectionFunctions do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  def function_for(:source_freshness_reports),
    do: &Collect.refresh_reports(:freshness, &1)

  def function_for(:source_refresh_budget_reports),
    do: &Collect.refresh_reports(:refresh_budget, &1)

  def function_for(:source_operational_readiness_reports),
    do: &Collect.refresh_reports(:operational_readiness, &1)

  def function_for(:source_quality_gate_reports),
    do: &Collect.refresh_reports(:quality_gate, &1)

  def function_for(:source_model_acceptance_reports),
    do: &Collect.refresh_reports(:model_acceptance, &1)

  def function_for(:source_validation_safety_case_summaries),
    do: &Collect.refresh_reports(:validation_safety_case, &1)

  def function_for(:source_schema_validation_reports),
    do: &Collect.refresh_reports(:schema_validation, &1)
end
