defmodule Orbital.ReplanningEvidence.SchemaValidationPressureEvents do
  @moduledoc false

  alias Orbital.ReplanningEvidence.PressureEvent
  alias Orbital.ReplanningEvidence.SchemaValidationSourceReports

  @fields ~w(validation_status validation_mode validated_contract validated_artifact_family
             artifact_path issue_severity issue_path issue_message error_count warning_count
             remediation_count remediation_category remediation_action source_validation_issue
             source_validation_remediation source_schema_validation_report)

  def pressure_branch(row, source_path, index),
    do: PressureEvent.branch(spec(), row, source_path, index)

  def pressure_event(row, source_path), do: PressureEvent.event(spec(), row, source_path)

  def reviewable?(row) do
    row["required_operator_action"] == "review_schema_validation" and
      row["issue_severity"] in ["error", "warning"]
  end

  def pressure_branches_from_sources(sources),
    do: PressureEvent.branches_from_sources(spec(), sources)

  defp spec do
    %{
      type: "schema_validation_pressure",
      scope: "schema_validation",
      reason: "schema_validation_review",
      reviewable: &reviewable?/1,
      fields: @fields,
      extra: fn _row -> %{"required_operator_action" => "review_schema_validation"} end,
      key: ["issue_path", "validated_contract"],
      identity: ["validated_contract", "issue_path", "artifact_path"],
      prefixes: {"derived_schema_validation_pressure_", "Derived schema-validation review "},
      rows: &SchemaValidationSourceReports.pressure_rows/1
    }
  end
end
