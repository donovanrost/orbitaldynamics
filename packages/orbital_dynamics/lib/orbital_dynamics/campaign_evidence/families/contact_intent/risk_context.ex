defmodule OrbitalDynamics.CampaignEvidence.Families.ContactIntent.RiskContext do
  @moduledoc """
  The risk-context declaration of the contact_intent family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "contact_intent_pressure_",
      match: %{
        ["type", "risk_type"] => "downlink_completion_gap",
        "feedback_scope" => "contact_intent"
      },
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"contact_ids", "contact_id"},
        {"source_activity_ids", ["source_activity_id", "source_activity_ids"]},
        {"ground_station_ids", "ground_station_id"},
        {"required_contact_values", "required_contacts"},
        {"planned_contact_values", "planned_contacts"},
        {"required_downlink_values_mb", "required_downlink_mb"},
        {"planned_downlink_values_mb", "planned_downlink_mb"},
        {"start_values_s", "starts_at_s"},
        {"end_values_s", "ends_at_s"},
        {"source_window_ids", "source_window_id"},
        {"timeline_ids", "timeline_id"},
        {"approval_statuses", "approval_status"},
        {"required_operator_actions", "required_operator_action"},
        {"scheduler_handoff_statuses", "scheduler_handoff_status"},
        {"invalid_scheduler_handoff_values", "invalid_scheduler_handoff"},
        {"invalid_scheduler_handoff_reasons", "invalid_scheduler_handoff_reason"},
        {"invalid_activity_input_values", "invalid_activity_input"},
        {"invalid_activity_input_reasons", "invalid_activity_input_reason"},
        {"gate_statuses", "contact_intent_gate_status"},
        {"policy_classifications", "policy_classification"},
        {"policy_bundle_ids", "policy_bundle_id"},
        {"station_availabilities", "station_availability"},
        {"station_contention_statuses", "station_contention_status"},
        {"station_calendar_entry_ids", "station_calendar_entry_id"},
        {"station_calendar_provider_ids", "station_calendar_provider_id"},
        {"station_calendar_provider_entry_ids", "station_calendar_provider_entry_id"},
        {"station_calendar_directions", ["station_calendar_directions"]},
        {"station_calendar_statuses", "station_calendar_status"},
        {"station_calendar_trust_boundary_statuses", "station_calendar_trust_boundary_status"},
        {"station_reservation_ids", "station_reservation_id"},
        {"station_reserved_by", "station_reserved_by"},
        {"station_reservation_statuses", "station_reservation_status"},
        {"station_reservation_match_statuses", "station_reservation_match_status"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"trust_boundaries", "trust_boundary"},
        {"derivation_reasons", ["derivation_reasons"]}
      ]
    }
  end
end
