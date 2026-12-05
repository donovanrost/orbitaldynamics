defmodule OrbitalDynamics.CampaignEvidence.Families.ResourceFilter.RiskContext do
  @moduledoc """
  The risk-context declaration of the resource_filter family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "resource_filter_pressure_",
      match: %{"feedback_scope" => "resource_filter"},
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"scenario_ids", "scenario_id"},
        {"spacecraft_ids", "spacecraft_id"},
        {"resource_fields", "resource_field"},
        {"available_values", ["available", "resource_availability_value"]},
        {"source_activity_ids", ["source_activity_id", "source_activity_ids"]},
        {"start_values_s", "starts_at_s"},
        {"end_values_s", "ends_at_s"},
        {"suppressed_reasons", "suppressed_reason"},
        {"source_quality_values", "source_quality"},
        {"resource_trust_boundary_statuses", "resource_trust_boundary_status"},
        {"fuel_margin_values",
         {:first, %{"resource_field" => "fuel_margin"}, ["fuel_margin", "resource_margin_value"]}},
        {"fuel_margin_threshold_values",
         {:first, %{"resource_field" => "fuel_margin"},
          ["fuel_margin_threshold", "resource_margin_threshold"]}},
        {"power_margin_values",
         {:first, %{"resource_field" => "power_margin"},
          ["power_margin", "resource_margin_value"]}},
        {"power_margin_threshold_values",
         {:first, %{"resource_field" => "power_margin"},
          ["power_margin_threshold", "resource_margin_threshold"]}},
        {"storage_margin_values",
         {:first, %{"resource_field" => "storage_margin"},
          ["storage_margin", "resource_margin_value"]}},
        {"storage_margin_threshold_values",
         {:first, %{"resource_field" => "storage_margin"},
          ["storage_margin_threshold", "resource_margin_threshold"]}},
        {"downlink_margin_values",
         {:first, %{"resource_field" => "downlink_margin"},
          ["downlink_margin", "resource_margin_value"]}},
        {"downlink_margin_threshold_values",
         {:first, %{"resource_field" => "downlink_margin"},
          ["downlink_margin_threshold", "resource_margin_threshold"]}},
        {"thermal_margin_values_c",
         {:first, %{"resource_field" => "thermal_margin_c"},
          ["thermal_margin_c", "resource_margin_value"]}},
        {"thermal_margin_threshold_values_c",
         {:first, %{"resource_field" => "thermal_margin_c"},
          ["thermal_margin_c_threshold", "resource_margin_threshold"]}},
        {"operator_training_requirement_count_values", "operator_training_requirement_count"},
        {"required_operator_roles", ["required_operator_roles"]},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"trust_boundaries", "trust_boundary"},
        {"derivation_reasons", ["derivation_reasons"]}
      ]
    }
  end
end
