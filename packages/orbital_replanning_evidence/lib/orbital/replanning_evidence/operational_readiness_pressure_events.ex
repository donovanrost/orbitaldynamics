defmodule Orbital.ReplanningEvidence.OperationalReadinessPressureEvents do
  @moduledoc false

  alias Orbital.ReplanningEvidence.Families.OperationalReadiness.SourceReports,
    as: OperationalReadinessSourceReports

  alias Orbital.ReplanningEvidence.PressureEvent

  @fields ~w(report_id source_artifact_type source_artifact_id readiness_level
             import_classification operational_readiness_status gate_count passed_gate_count
             review_gate_count analysis_gate_count blocked_gate_count readiness_gate_id
             readiness_gate_status readiness_gate_classification readiness_gate_reason
             analysis_mode analysis_mode_source gate_status_counts gate_classification_counts
             passed_gate_ids review_required_gate_ids analysis_only_gate_ids blocked_gate_ids
             non_passed_gate_ids evidence required_operator_action assumptions
             source_operational_readiness_gate source_operational_readiness_report)

  def pressure_branch(row, source_path, index),
    do: PressureEvent.branch(spec(), row, source_path, index)

  def pressure_event(row, source_path), do: PressureEvent.event(spec(), row, source_path)

  def reviewable?(row) do
    row["required_operator_action"] in [
      "review_operational_readiness",
      "record_operational_readiness_analysis_only",
      "review_blocked_operational_readiness"
    ] and
      (row["readiness_gate_status"] not in [nil, "passed"] or
         row["import_classification"] in ["review_only", "analysis_only", "blocked"] or
         row["operational_readiness_status"] in ["review_required", "analysis_only", "blocked"])
  end

  def pressure_branches_from_sources(sources),
    do: PressureEvent.branches_from_sources(spec(), sources)

  defp spec do
    %{
      type: "operational_readiness_pressure",
      scope: "operational_readiness",
      reason: "operational_readiness_review",
      reviewable: &reviewable?/1,
      fields: @fields,
      extra: &extra/1,
      key: ["readiness_gate_id", "report_id", "source_artifact_id"],
      identity: ["readiness_gate_id", "report_id", "source_artifact_id", "import_classification"],
      prefixes:
        {"derived_operational_readiness_pressure_", "Derived operational-readiness review "},
      rows: &OperationalReadinessSourceReports.pressure_rows/1
    }
  end

  defp extra(row) do
    OperationalReadinessSourceReports.operator_training_context(row)
    |> Map.merge(OperationalReadinessSourceReports.import_readiness_context(row))
    |> Map.merge(OperationalReadinessSourceReports.schema_validation_context(row))
    |> Map.merge(OperationalReadinessSourceReports.resource_availability_context(row))
  end
end
