defmodule OrbitalDynamics.CampaignPlanner.OperationalReadinessSourceReports do
  @moduledoc false

  # Operational readiness reports, readiness gate summaries and the
  # operational summaries given to candidate refresh. Mission state result
  # artifacts are read from the mission state as given.

  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection
  alias __MODULE__.{Context, PressureRows}

  @report_keys ["source_operational_readiness_report", "operational_readiness_report"]
  @gate_summary_keys [
    "source_operational_readiness_gate_summary",
    "operational_readiness_gate_summary"
  ]
  @input_keys [
    "source_operational_readiness_report",
    "operational_readiness_report",
    "source_operational_import_eligibility_summary",
    "operational_import_eligibility_summary",
    "source_operational_readiness_gate_summary",
    "operational_readiness_gate_summary",
    "source_operational_execution_boundary_summary",
    "operational_execution_boundary_summary"
  ]

  def operational_readiness_reports(mission_state) do
    direct(mission_state, @report_keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", @report_keys)
  end

  def prior_plan_operational_readiness_reports(prior_plan),
    do: prior_plan_reports(prior_plan, "operational_readiness_report.v1", @report_keys)

  def operational_readiness_gate_summaries(mission_state) do
    direct(mission_state, @gate_summary_keys) ++
      Collection.typed_or_embedded(
        mission_state,
        "mission_state",
        "operational_readiness_gate_summary.v1",
        @gate_summary_keys,
        inherit_self: true
      )
  end

  def prior_plan_operational_readiness_gate_summaries(prior_plan),
    do:
      prior_plan_reports(prior_plan, "operational_readiness_gate_summary.v1", @gate_summary_keys)

  def pressure_sources(mission_state) do
    operational_readiness_reports(mission_state) ++
      operational_readiness_gate_summaries(mission_state)
  end

  def prior_plan_pressure_sources(prior_plan) do
    prior_plan_operational_readiness_reports(prior_plan) ++
      prior_plan_operational_readiness_gate_summaries(prior_plan)
  end

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for(key <- @input_keys, do: {key, &direct(&1, [key])})
    )
  end

  defdelegate pressure_rows(sources), to: PressureRows
  defdelegate pressure_rows_for_report(report), to: PressureRows

  def operator_training_context(%{} = row), do: Context.operator_training_context(row)
  def import_readiness_context(%{} = row), do: Context.import_readiness_context(row)
  def schema_validation_context(%{} = row), do: Context.schema_validation_context(row)
  def resource_availability_context(%{} = row), do: Context.resource_availability_context(row)

  defp prior_plan_reports(prior_plan, contract, keys) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct(prior_plan, "prior_plan", keys) ++
      Collection.typed_or_embedded(prior_plan, "prior_plan", contract, keys, inherit_self: true)
  end

  defp direct(mission_state, keys),
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", keys)
end
