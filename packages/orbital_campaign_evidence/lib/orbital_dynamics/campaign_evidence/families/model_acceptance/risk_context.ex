defmodule OrbitalDynamics.CampaignEvidence.Families.ModelAcceptance.RiskContext do
  @moduledoc """
  The risk-context declaration of the model_acceptance family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "model_acceptance_",
      match: [%{"feedback_scope" => "model_acceptance"}, %{"type" => "model_acceptance_pressure"}],
      fields: [
        {"report_ids", "report_id"},
        {"intended_uses", "intended_use"},
        {"statuses", "model_acceptance_status"},
        {"model_ids", "model_id"},
        {"model_statuses", "model_status"},
        {"validation_levels", "validation_level"},
        {"model_reasons", "model_reason"},
        {"status_count_maps", "status_counts"},
        {"validation_level_count_maps", "validation_level_counts"},
        {"model_ids_by_status", "model_ids_by_status"},
        {"model_ids_by_validation_level", "model_ids_by_validation_level"},
        {"model_ids_by_intended_use", "model_ids_by_intended_use"},
        {"required_operator_actions", "required_operator_action"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"feedback_keys", "feedback_key"},
        {"trust_boundaries", "trust_boundary"}
      ]
    }
  end
end
