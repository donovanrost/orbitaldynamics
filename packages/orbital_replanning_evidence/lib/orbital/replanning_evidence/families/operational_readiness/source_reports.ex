defmodule Orbital.ReplanningEvidence.Families.OperationalReadiness.SourceReports do
  @moduledoc false

  alias __MODULE__.{Context, PressureRows}
  alias Orbital.CampaignEvidence.Families.SourceEntries

  def operational_readiness_reports(mission_state),
    do: SourceEntries.mission_state(:operational_readiness, mission_state)

  def prior_plan_operational_readiness_reports(prior_plan),
    do: SourceEntries.prior_plan(:operational_readiness, prior_plan)

  def operational_readiness_gate_summaries(mission_state),
    do: SourceEntries.mission_state(:operational_readiness_gate_summary, mission_state)

  def prior_plan_operational_readiness_gate_summaries(prior_plan),
    do: SourceEntries.prior_plan(:operational_readiness_gate_summary, prior_plan)

  def pressure_sources(mission_state) do
    operational_readiness_reports(mission_state) ++
      operational_readiness_gate_summaries(mission_state)
  end

  def prior_plan_pressure_sources(prior_plan) do
    prior_plan_operational_readiness_reports(prior_plan) ++
      prior_plan_operational_readiness_gate_summaries(prior_plan)
  end

  defdelegate pressure_rows(sources), to: PressureRows
  defdelegate pressure_rows_for_report(report), to: PressureRows

  def operator_training_context(%{} = row), do: Context.operator_training_context(row)
  def import_readiness_context(%{} = row), do: Context.import_readiness_context(row)
  def schema_validation_context(%{} = row), do: Context.schema_validation_context(row)
  def resource_availability_context(%{} = row), do: Context.resource_availability_context(row)
end
