defmodule OrbitalDynamics.CampaignPlanner.QualityGateSourceReports do
  @moduledoc false

  # Quality gate reports and operational quality gate summaries. Mission
  # state result artifacts are read from the mission state as given.

  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection
  alias __MODULE__.{PressureRows, SummaryRows}

  @report_keys ["source_quality_gate_report", "quality_gate_report"]
  @summary_keys [
    "source_operational_quality_gate_summary",
    "operational_quality_gate_summary",
    "source_operational_quality_gate_unavailable_resource_summary",
    "operational_quality_gate_unavailable_resource_summary",
    "source_operational_quality_gate_operator_training_summary",
    "operational_quality_gate_operator_training_summary",
    "source_operational_quality_gate_schema_validation_summary",
    "operational_quality_gate_schema_validation_summary",
    "source_operational_quality_gate_import_readiness_summary",
    "operational_quality_gate_import_readiness_summary"
  ]

  def quality_gate_reports(mission_state) do
    Collection.direct(Collection.stringified(mission_state), "mission_state", @report_keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", @report_keys)
  end

  def quality_gate_reports(mission_state, key) when key in @report_keys,
    do: direct(mission_state, key)

  def prior_plan_quality_gate_reports(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct(prior_plan, "prior_plan", @report_keys) ++
      Collection.typed_or_embedded(
        prior_plan,
        "prior_plan",
        "quality_gate_report.v1",
        @report_keys,
        inherit_self: true
      )
  end

  def operational_quality_gate_summary_reports(mission_state) do
    Collection.direct(Collection.stringified(mission_state), "mission_state", @summary_keys) ++
      Collection.embedded(mission_state, "mission_state", @summary_keys)
  end

  def operational_quality_gate_summary_reports(mission_state, key) when is_binary(key),
    do: direct(mission_state, key)

  # The result artifact step reads `prior_plan` reports below the summary
  # keys joined as its path prefix, as it always has.
  def prior_plan_quality_gate_summary_reports(prior_plan) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct(prior_plan, "prior_plan", @summary_keys) ++
      Collection.embedded(prior_plan, @summary_keys, ["prior_plan"])
  end

  def pressure_sources(mission_state),
    do:
      quality_gate_reports(mission_state) ++
        operational_quality_gate_summary_reports(mission_state)

  def prior_plan_pressure_sources(prior_plan) do
    prior_plan_quality_gate_reports(prior_plan) ++
      prior_plan_quality_gate_summary_reports(prior_plan)
  end

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for(key <- @report_keys ++ @summary_keys, do: {key, &direct(&1, key)})
    )
  end

  defdelegate pressure_rows(sources), to: PressureRows
  defdelegate pressure_rows_for_report(report), to: SummaryRows
  defdelegate resource_context(row), to: SummaryRows
  defdelegate schema_validation_context(row), to: SummaryRows
  defdelegate import_readiness_context(row), to: SummaryRows

  defp direct(mission_state, key),
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])
end
