defmodule OrbitalDynamics.CampaignEvidence.Families.ContactContentionResolution.RiskContext do
  @moduledoc """
  The risk-context declaration of the contact_contention_resolution family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "contact_contention_resolution_pressure_",
      match: %{"feedback_scope" => "contact_contention_resolution"},
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"contact_ids", "contact_id"},
        {"selected_contact_ids", "selected_contact_id"},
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
        {"selected_priority_sources", "selected_priority_source"},
        {"selection_reasons", "selection_reason"},
        {"resolution_selection_rules", "resolution_selection_rule"},
        {"priority_override_count_values", "resolution_priority_override_count"},
        {"priority_override_contact_ids", ["resolution_priority_override_contact_ids"]},
        {"review_statuses", "review_status"},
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
