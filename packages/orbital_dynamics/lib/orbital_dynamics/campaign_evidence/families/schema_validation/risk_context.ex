defmodule OrbitalDynamics.CampaignEvidence.Families.SchemaValidation.RiskContext do
  @moduledoc """
  The risk-context declaration of the schema_validation family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "schema_validation_",
      match: [
        %{"feedback_scope" => "schema_validation"},
        %{"type" => "schema_validation_pressure"}
      ],
      fields: [
        {"statuses", "validation_status"},
        {"modes", "validation_mode"},
        {"validated_contracts", "validated_contract"},
        {"artifact_families", "validated_artifact_family"},
        {"artifact_paths", "artifact_path"},
        {"issue_severities", "issue_severity"},
        {"issue_paths", "issue_path"},
        {"error_count_values", "error_count"},
        {"warning_count_values", "warning_count"},
        {"remediation_count_values", "remediation_count"},
        {"remediation_categories", "remediation_category"},
        {"remediation_actions", "remediation_action"},
        {"required_operator_actions", "required_operator_action"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"feedback_keys", "feedback_key"},
        {"trust_boundaries", "trust_boundary"}
      ]
    }
  end
end
