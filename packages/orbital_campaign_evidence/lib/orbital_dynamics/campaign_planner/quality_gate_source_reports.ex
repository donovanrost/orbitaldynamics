defmodule OrbitalDynamics.CampaignPlanner.QualityGateSourceReports do
  @moduledoc false

  alias __MODULE__.{PressureRows, SummaryRows}
  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def quality_gate_reports(mission_state),
    do: SourceEntries.mission_state(:quality_gate, mission_state)

  def prior_plan_quality_gate_reports(prior_plan),
    do: SourceEntries.prior_plan(:quality_gate, prior_plan)

  def operational_quality_gate_summary_reports(mission_state),
    do: SourceEntries.mission_state(:quality_gate_summary, mission_state)

  def prior_plan_quality_gate_summary_reports(prior_plan),
    do: SourceEntries.prior_plan(:quality_gate_summary, prior_plan)

  def pressure_sources(mission_state),
    do:
      quality_gate_reports(mission_state) ++
        operational_quality_gate_summary_reports(mission_state)

  def prior_plan_pressure_sources(prior_plan) do
    prior_plan_quality_gate_reports(prior_plan) ++
      prior_plan_quality_gate_summary_reports(prior_plan)
  end

  defdelegate pressure_rows(sources), to: PressureRows
  defdelegate pressure_rows_for_report(report), to: SummaryRows
  defdelegate resource_context(row), to: SummaryRows
  defdelegate schema_validation_context(row), to: SummaryRows
  defdelegate import_readiness_context(row), to: SummaryRows
end
