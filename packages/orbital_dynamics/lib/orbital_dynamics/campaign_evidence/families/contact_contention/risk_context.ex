defmodule OrbitalDynamics.CampaignEvidence.Families.ContactContention.RiskContext do
  @moduledoc """
  The risk-context declaration of the contact_contention family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "contact_contention_pressure_",
      match: %{"feedback_scope" => "contact_contention"},
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"contact_ids", "contact_id"},
        {"scenario_ids", "scenario_id"},
        {"spacecraft_ids", "spacecraft_id"},
        {"ground_station_ids", "ground_station_id"},
        {"source_activity_ids", ["source_activity_id", "source_activity_ids"]},
        {"source_window_ids", ["source_window_id", "source_window_ids"]},
        {"required_contact_values", "required_contacts"},
        {"planned_contact_values", "planned_contacts"},
        {"required_downlink_values_mb", "required_downlink_mb"},
        {"planned_downlink_values_mb", "planned_downlink_mb"},
        {"start_values_s", "starts_at_s"},
        {"end_values_s", "ends_at_s"},
        {"group_ids", "contention_group_id"},
        {"resource_scopes", "contention_resource_scope"},
        {"contention_contact_ids", ["contention_contact_ids"]},
        {"required_operator_actions", "required_operator_action"},
        {"approval_statuses", "approval_status"},
        {"operator_action_reasons", "operator_action_reason"},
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
