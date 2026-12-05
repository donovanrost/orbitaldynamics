defmodule OrbitalDynamics.CampaignEvidence.Families.ExecutionSuccessFeedback.RiskContext do
  @moduledoc """
  The risk-context declaration of the execution_success_feedback family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "execution_success_feedback_",
      match: %{
        ["type", "risk_type"] => {:in, ["command_success_rate_low", "maneuver_success_rate_low"]}
      },
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"activity_ids", "activity_id"},
        {"scenario_ids", "scenario_id"},
        {"timeline_ids", "timeline_id"},
        {"source_activity_ids", ["source_activity_id", "source_activity_ids"]},
        {"replacement_activity_ids", "replacement_activity_id"},
        {"command_success_factor_values", "command_success_factor"},
        {"maneuver_success_factor_values", "maneuver_success_factor"},
        {"command_results", "command_result"},
        {"maneuver_results", "maneuver_result"},
        {"realized_statuses", "realized_status"},
        {"ground_station_ids", "ground_station_id"},
        {"planned_ground_station_ids", "planned_ground_station_id"},
        {"realized_ground_station_ids", "realized_ground_station_id"},
        {"ground_station_match_statuses", "ground_station_match_status"},
        {"directions", "direction"},
        {"planned_directions", "planned_direction"},
        {"realized_directions", "realized_direction"},
        {"direction_match_statuses", "direction_match_status"},
        {"source_window_ids", "source_window_id"},
        {"planned_source_window_ids", "planned_source_window_id"},
        {"realized_source_window_ids", "realized_source_window_id"},
        {"source_window_match_statuses", "source_window_match_status"},
        {"command_identity_mismatch_fields", ["command_identity_mismatch_fields"]},
        {"start_values_s", "starts_at_s"},
        {"end_values_s", "ends_at_s"},
        {"changed_fields", ["changed_fields"]},
        {"status_transition_maps", "status_transition"},
        {"transition_types", "transition_type"},
        {"transition_categories", "transition_category"},
        {"transition_reasons", "transition_reason"},
        {"required_operator_actions", "required_operator_action"},
        {"requires_operator_review_values", "requires_operator_review"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"feedback_keys", "feedback_key"},
        {"trust_boundaries", "trust_boundary"},
        {"derivation_reasons", ["derivation_reasons"]}
      ]
    }
  end
end
