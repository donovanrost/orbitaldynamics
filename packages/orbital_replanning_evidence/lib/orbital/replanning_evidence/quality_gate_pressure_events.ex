defmodule Orbital.ReplanningEvidence.QualityGatePressureEvents do
  @moduledoc false

  alias Orbital.ReplanningEvidence.Families.OperationalReadiness.SourceReports,
    as: OperationalReadinessSourceReports

  alias Orbital.ReplanningEvidence.PressureEvent
  alias Orbital.ReplanningEvidence.QualityGateSourceReports

  @fields ~w(report_id source_artifact_type source_artifact_id source_readiness_report_id
             readiness_level import_classification quality_gate_status gate_count passed_gate_count
             review_gate_count analysis_gate_count blocked_gate_count gate_id gate_status
             gate_classification gate_reason analysis_mode analysis_mode_source assumptions
             source_quality_gate_row source_quality_gate_report)

  def pressure_branch(row, source_path, index),
    do: PressureEvent.branch(spec(), row, source_path, index)

  def pressure_event(row, source_path), do: PressureEvent.event(spec(), row, source_path)

  def reviewable?(row), do: row["gate_status"] not in [nil, "passed"]

  def pressure_branches_from_sources(sources),
    do: PressureEvent.branches_from_sources(spec(), sources)

  defp spec do
    %{
      type: "quality_gate_pressure",
      scope: "quality_gate",
      reason: "quality_gate_review",
      reviewable: &reviewable?/1,
      fields: @fields,
      extra: &extra/1,
      key: ["gate_id", "report_id"],
      identity: ["gate_id", "report_id", "source_artifact_id", "gate_status"],
      prefixes: {"derived_quality_gate_pressure_", "Derived quality-gate review "},
      rows: &QualityGateSourceReports.pressure_rows/1
    }
  end

  defp extra(row) do
    %{"required_operator_action" => pressure_action(row["gate_classification"])}
    |> Map.merge(OperationalReadinessSourceReports.operator_training_context(row))
    |> Map.merge(QualityGateSourceReports.import_readiness_context(row))
    |> Map.merge(QualityGateSourceReports.schema_validation_context(row))
    |> Map.merge(QualityGateSourceReports.resource_context(row))
  end

  defp pressure_action("analysis_only"), do: "record_operational_readiness_analysis_only"
  defp pressure_action("blocked"), do: "review_blocked_operational_readiness"
  defp pressure_action(_classification), do: "review_operational_readiness"
end
