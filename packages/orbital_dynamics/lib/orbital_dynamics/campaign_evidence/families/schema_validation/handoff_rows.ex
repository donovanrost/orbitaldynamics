defmodule OrbitalDynamics.CampaignEvidence.Families.SchemaValidation.HandoffRows do
  @moduledoc "The Cadence import manifest row of a schema validation review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("schema_validation", "review_schema_validation", "present",
          has_import: false
        ) ++
          [
            {"schema_validation_gate", {:const, "artifact_contract_validation"}},
            {"schema_validation_gate_status", "validation_status"},
            {"schema_validation_issue_count",
             {:fun, fn row -> (row["error_count"] || 0) + (row["warning_count"] || 0) end}}
          ],
      passthrough: [
        "source",
        "subject_id",
        "required_operator_action",
        "reason",
        "validation_status",
        "validation_mode",
        "validated_contract",
        "validated_artifact_family",
        "artifact_path",
        "issue_severity",
        "issue_path",
        "issue_message",
        "error_count",
        "warning_count",
        "remediation_count",
        "remediation_category",
        "remediation_action",
        "source_validation_issue",
        "source_validation_remediation",
        "source_schema_validation_report"
      ]
    }
  end
end
