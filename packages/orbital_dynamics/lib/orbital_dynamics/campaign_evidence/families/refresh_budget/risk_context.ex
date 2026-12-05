defmodule OrbitalDynamics.CampaignEvidence.Families.RefreshBudget.RiskContext do
  @moduledoc """
  The risk-context declaration of the refresh_budget family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "refresh_budget_",
      match: [%{"feedback_scope" => "refresh_budget"}, %{"type" => "refresh_budget_pressure"}],
      fields: [
        {"statuses", "refresh_budget_status"},
        {"candidate_limit_statuses", "candidate_limit_status"},
        {"input_candidate_count_values", "input_candidate_count"},
        {"kept_candidate_count_values", "kept_candidate_count"},
        {"dropped_candidate_count_values", "dropped_candidate_count"},
        {"invalid_limit_count_values", "invalid_limit_count"},
        {"current_max_candidate_activity_values", "current_max_candidate_activities"},
        {"relaxed_max_candidate_activity_values", "relaxed_max_candidate_activities"},
        {"required_operator_actions", "required_operator_action"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"feedback_keys", "feedback_key"},
        {"trust_boundaries", "trust_boundary"}
      ]
    }
  end
end
