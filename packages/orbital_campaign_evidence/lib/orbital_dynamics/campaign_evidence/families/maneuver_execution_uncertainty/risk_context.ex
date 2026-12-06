defmodule OrbitalDynamics.CampaignEvidence.Families.ManeuverExecutionUncertainty.RiskContext do
  @moduledoc """
  The risk-context declaration of the maneuver_execution_uncertainty family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "maneuver_execution_uncertainty_",
      match: [
        %{
          ["type", "risk_type"] =>
            {:in,
             ["maneuver_execution_uncertainty_high", "maneuver_execution_uncertainty_missing"]}
        },
        %{"feedback_scope" => "maneuver_execution_uncertainty"}
      ],
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"activity_ids", "activity_id"},
        {"timeline_ids", "timeline_id"},
        {"maneuver_ids", "maneuver_id"},
        {"scenario_ids", "scenario_id"},
        {"source_activity_ids", ["source_activity_id", "source_activity_ids"]},
        {"replacement_activity_ids", "replacement_activity_id"},
        {"statuses", "execution_uncertainty_status"},
        {"sources", "execution_uncertainty_source"},
        {"maps", "execution_uncertainty"},
        {"timing_3sigma_values_s", "timing_3sigma_s"},
        {"timing_3sigma_threshold_values_s", "timing_3sigma_threshold_s"},
        {"delta_v_3sigma_vectors_km_s", "delta_v_3sigma_km_s"},
        {"delta_v_3sigma_magnitude_values_km_s", "delta_v_3sigma_magnitude_km_s"},
        {"delta_v_3sigma_magnitude_threshold_values_km_s",
         "delta_v_3sigma_magnitude_threshold_km_s"},
        {"start_values_s", "starts_at_s"},
        {"end_values_s", "ends_at_s"},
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
