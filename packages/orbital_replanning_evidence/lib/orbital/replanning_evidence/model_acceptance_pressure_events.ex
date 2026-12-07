defmodule Orbital.ReplanningEvidence.ModelAcceptancePressureEvents do
  @moduledoc false

  alias Orbital.ReplanningEvidence.ModelAcceptanceSourceReports
  alias Orbital.ReplanningEvidence.PressureEvent

  @fields ~w(report_id intended_use model_acceptance_status model_count accepted_count
             review_required_count blocked_count unknown_model_count status_counts
             validation_level_counts model_ids_by_status model_ids_by_validation_level
             model_ids_by_intended_use model_id validation_level model_status model_reason
             source_model_acceptance_row source_model_acceptance_report)

  def pressure_branch(row, source_path, index),
    do: PressureEvent.branch(spec(), row, source_path, index)

  def pressure_event(row, source_path), do: PressureEvent.event(spec(), row, source_path)

  def reviewable?(row),
    do:
      row["model_status"] in ["review_required", "blocked"] or
        row["validation_level"] == "unknown"

  def pressure_branches_from_sources(sources),
    do: PressureEvent.branches_from_sources(spec(), sources)

  defp spec do
    %{
      type: "model_acceptance_pressure",
      scope: "model_acceptance",
      reason: "model_acceptance_review",
      reviewable: &reviewable?/1,
      fields: @fields,
      extra: &%{"required_operator_action" => pressure_action(&1)},
      key: ["model_id", "report_id"],
      identity: ["model_id", "report_id", "intended_use", "model_status"],
      prefixes: {"derived_model_acceptance_pressure_", "Derived model-acceptance review "},
      rows: &ModelAcceptanceSourceReports.pressure_rows/1
    }
  end

  defp pressure_action(%{"model_status" => "blocked"}), do: "review_blocked_model_acceptance"
  defp pressure_action(_row), do: "review_model_acceptance"
end
