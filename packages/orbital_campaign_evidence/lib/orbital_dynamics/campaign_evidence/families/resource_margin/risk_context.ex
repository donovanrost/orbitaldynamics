defmodule OrbitalDynamics.CampaignEvidence.Families.ResourceMargin.RiskContext do
  @moduledoc """
  The risk-context declaration of the resource_margin family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "resource_margin_",
      match: [
        %{
          "resource_field" =>
            {:in,
             [
               "fuel_margin",
               "power_margin",
               "storage_margin",
               "downlink_margin",
               "thermal_margin_c"
             ]}
        },
        %{
          "type" =>
            {:in,
             [
               "fuel_margin_low",
               "power_margin_low",
               "storage_margin_low",
               "downlink_margin_low",
               "thermal_margin_c_low"
             ]}
        }
      ],
      fields: [
        {"risk_types", "resource_margin_risk_type"},
        {"spacecraft_ids", "spacecraft_id"},
        {"scenario_ids", "scenario_id"},
        {"timeline_ids", "timeline_id"},
        {"source_activity_ids", ["source_activity_id", "source_activity_ids"]},
        {"replacement_activity_ids", "replacement_activity_id"},
        {"fields", "resource_field"},
        {"values", "resource_margin_value"},
        {"threshold_values", "resource_margin_threshold"},
        {"field_value_maps", "resource_margin_field_value"},
        {"source_quality_values", "source_quality"},
        {"start_values_s", "starts_at_s"},
        {"end_values_s", "ends_at_s"},
        {"diff_statuses", "diff_status"},
        {"changed_fields", ["changed_fields"]},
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
