defmodule OrbitalDynamics.CampaignEvidence.Families.ResourceProjection.RiskContext do
  @moduledoc """
  The risk-context declaration of the resource_projection family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "resource_projection_pressure_",
      match: %{"feedback_scope" => "resource_projection"},
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"scenario_ids", "scenario_id"},
        {"spacecraft_ids", "spacecraft_id"},
        {"ground_station_ids", "ground_station_id"},
        {"resource_fields", "resource_field"},
        {"source_activity_ids", ["source_activity_id", "source_activity_ids"]},
        {"required_contact_values", "required_contacts"},
        {"planned_contact_values", "planned_contacts"},
        {"required_downlink_values_mb", "required_downlink_mb"},
        {"planned_downlink_values_mb", "planned_downlink_mb"},
        {"start_values_s", "starts_at_s"},
        {"end_values_s", "ends_at_s"},
        {"downlink_demand_sources", ["downlink_demand_sources"]},
        {"downlink_completion_sources", ["downlink_completion_sources"]},
        {"available_values", ["available", "resource_availability_value"]},
        {"degraded_values", "degraded"},
        {"payload_available_values", "payload_available"},
        {"spacecraft_available_values", "spacecraft_available"},
        {"antenna_available_values", "antenna_available"},
        {"modes", "mode"},
        {"incompatible_activity_types", ["incompatible_activity_types"]},
        {"storage_margin_values",
         {:first, %{"resource_field" => "storage_margin"},
          ["storage_margin", "resource_margin_value"]}},
        {"storage_margin_threshold_values",
         {:first, %{"resource_field" => "storage_margin"},
          ["storage_margin_threshold", "resource_margin_threshold"]}},
        {"projected_storage_overflow_values_mb", "projected_storage_overflow_mb"},
        {"downlink_margin_values",
         {:first, %{"resource_field" => "downlink_margin"},
          ["downlink_margin", "resource_margin_value"]}},
        {"downlink_margin_threshold_values",
         {:first, %{"resource_field" => "downlink_margin"},
          ["downlink_margin_threshold", "resource_margin_threshold"]}},
        {"projected_downlink_shortfall_values_mb", "projected_downlink_shortfall_mb"},
        {"power_margin_values",
         {:first, %{"resource_field" => "power_margin"},
          ["power_margin", "resource_margin_value"]}},
        {"power_margin_threshold_values",
         {:first, %{"resource_field" => "power_margin"},
          ["power_margin_threshold", "resource_margin_threshold"]}},
        {"projected_battery_overuse_values_wh", "projected_battery_overuse_wh"},
        {"thermal_margin_values_c",
         {:first, %{"resource_field" => "thermal_margin_c"},
          ["thermal_margin_c", "resource_margin_value"]}},
        {"thermal_margin_threshold_values_c",
         {:first, %{"resource_field" => "thermal_margin_c"},
          ["thermal_margin_c_threshold", "resource_margin_threshold"]}},
        {"source_quality_values", "source_quality"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"trust_boundaries", "trust_boundary"},
        {"derivation_reasons", ["derivation_reasons"]}
      ]
    }
  end
end
