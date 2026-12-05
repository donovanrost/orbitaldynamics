defmodule OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.RiskContext do
  @moduledoc """
  The risk-context declaration of the link_capacity family: which risk rows belong to it and which of
  their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "link_capacity_pressure_",
      match: %{
        "feedback_scope" => "link_capacity",
        ["type", "risk_type"] => "downlink_completion_gap"
      },
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"ground_station_ids", "ground_station_id"},
        {"required_contact_values", "required_contacts"},
        {"planned_contact_values", "planned_contacts"},
        {"required_downlink_values_mb", "required_downlink_mb"},
        {"planned_downlink_values_mb", "planned_downlink_mb"},
        {"start_values_s", "starts_at_s"},
        {"end_values_s", "ends_at_s"},
        {"source_activity_ids", ["source_activity_ids"]},
        {"source_window_ids", ["source_window_id", "source_window_ids"]},
        {"selected_capacity_adjusted_throughput_values_mb",
         "selected_capacity_adjusted_throughput_mb"},
        {"selected_downlink_shortfall_values_mb", "selected_downlink_shortfall_mb"},
        {"actual_throughput_values_mb", "actual_throughput_mb"},
        {"actual_downlink_completion_ratio_values", "actual_downlink_completion_ratio"},
        {"actual_downlink_shortfall_values_mb", "actual_downlink_shortfall_mb"},
        {"downlink_requirement_statuses", "downlink_requirement_status"},
        {"actual_downlink_requirement_statuses", "actual_downlink_requirement_status"},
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
