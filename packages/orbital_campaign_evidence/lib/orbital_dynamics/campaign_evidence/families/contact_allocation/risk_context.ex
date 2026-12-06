defmodule OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.RiskContext do
  @moduledoc """
  The risk-context declaration of the contact_allocation family: which risk rows belong to it and which of
  their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "contact_allocation_pressure_",
      match: %{"feedback_scope" => "contact_allocation"},
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"contact_ids", "contact_id"},
        {"scenario_ids", "scenario_id"},
        {"spacecraft_ids", "spacecraft_id"},
        {"ground_station_ids", "ground_station_id"},
        {"source_activity_ids", ["source_activity_id", "source_activity_ids"]},
        {"source_window_ids", "source_window_id"},
        {"required_contact_values", "required_contacts"},
        {"planned_contact_values", "planned_contacts"},
        {"required_downlink_values_mb", "required_downlink_mb"},
        {"planned_downlink_values_mb", "planned_downlink_mb"},
        {"start_values_s", "starts_at_s"},
        {"end_values_s", "ends_at_s"},
        {"realized_statuses", "realized_status"},
        {"contact_results", "contact_result"},
        {"allocation_statuses", "allocation_status"},
        {"effective_allocation_statuses", "effective_allocation_status"},
        {"allocation_reasons", "allocation_reason"},
        {"review_statuses", "review_status"},
        {"approval_statuses", "approval_status"},
        {"policy_classifications", "policy_classification"},
        {"policy_bundle_ids", "policy_bundle_id"},
        {"station_reservation_ids", "station_reservation_id"},
        {"station_reserved_by", "station_reserved_by"},
        {"station_reservation_statuses", "station_reservation_status"},
        {"station_reservation_match_statuses", "station_reservation_match_status"},
        {"station_calendar_entry_ids", "station_calendar_entry_id"},
        {"station_calendar_entry_statuses", "station_calendar_entry_status"},
        {"station_calendar_directions", ["station_calendar_directions"]},
        {"downlink_demand_sources", ["downlink_demand_sources"]},
        {"downlink_completion_sources", ["downlink_completion_sources"]},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"trust_boundaries", "trust_boundary"},
        {"derivation_reasons", ["derivation_reasons"]}
      ]
    }
  end
end
