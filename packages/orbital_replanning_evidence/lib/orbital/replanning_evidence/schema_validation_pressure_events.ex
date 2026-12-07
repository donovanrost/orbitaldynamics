defmodule Orbital.ReplanningEvidence.SchemaValidationPressureEvents do
  @moduledoc false

  import Orbital.ReplanningEvidence.PressureSupport,
    only: [operator_review_trust_boundary: 1]

  alias Orbital.ReplanningEvidence.PressureSupport

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias Orbital.ReplanningEvidence.SchemaValidationSourceReports

  def pressure_branch(row, source_path, index) do
    row
    |> pressure_event(source_path)
    |> PressureSupport.event_branch(
      {"derived_schema_validation_pressure_", "Derived schema-validation review "},
      source_path,
      fn -> pressure_identity(row, index) end
    )
  end

  def pressure_event(row, source_path) do
    if reviewable?(row) do
      %{
        "type" => "schema_validation_pressure",
        "validation_status" => row["validation_status"],
        "validation_mode" => row["validation_mode"],
        "validated_contract" => row["validated_contract"],
        "validated_artifact_family" => row["validated_artifact_family"],
        "artifact_path" => row["artifact_path"],
        "issue_severity" => row["issue_severity"],
        "issue_path" => row["issue_path"],
        "issue_message" => row["issue_message"],
        "error_count" => row["error_count"],
        "warning_count" => row["warning_count"],
        "remediation_count" => row["remediation_count"],
        "remediation_category" => row["remediation_category"],
        "remediation_action" => row["remediation_action"],
        "required_operator_action" => "review_schema_validation",
        "derivation_reasons" => ["schema_validation_review"],
        "feedback_source" => source_path,
        "feedback_scope" => "schema_validation",
        "feedback_key" => row["issue_path"] || row["validated_contract"] || "schema_validation",
        "trust_boundary" => operator_review_trust_boundary(row),
        "source_validation_issue" => row["source_validation_issue"],
        "source_validation_remediation" => row["source_validation_remediation"],
        "source_schema_validation_report" => row["source_schema_validation_report"]
      }
      |> Encoding.compact_map()
    end
  end

  def reviewable?(row) do
    row["required_operator_action"] == "review_schema_validation" and
      row["issue_severity"] in ["error", "warning"]
  end

  def pressure_branches_from_sources(sources) do
    PressureSupport.branches_from_sources(
      sources,
      &SchemaValidationSourceReports.pressure_rows/1,
      &pressure_branch/3
    )
  end

  defp pressure_identity(row, index) do
    [
      row["validated_contract"],
      row["issue_path"],
      row["artifact_path"],
      index
    ]
    |> Enum.find(&(&1 not in [nil, ""]))
    |> Branch.fragment()
  end
end
