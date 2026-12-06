defmodule OrbitalDynamics.CampaignEvidence.Families.ObjectiveSatisfaction.RiskContext do
  @moduledoc """
  The risk-context declaration of the objective_satisfaction family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "objective_satisfaction_pressure_",
      match: %{"feedback_scope" => "objective_satisfaction"},
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"objective_ids", "objective_id"},
        {"objective_types", "objective_type"},
        {"objective_statuses", "objective_status"},
        {"source_objective_statuses", "source_objective_status"},
        {"latency_objective_values", "latency_objective"},
        {"target_ids", "target_id"},
        {"scenario_ids", "scenario_id"},
        {"spacecraft_ids", "spacecraft_id"},
        {"branch_ids", "branch_id"},
        {"ground_station_ids", "ground_station_id"},
        {"collection_ids", ["collection_id", "collection_ids"]},
        {"product_ids", ["product_id", "product_ids"]},
        {"payload_ids", ["payload_id", "payload_ids"]},
        {"instrument_ids", ["instrument_id", "instrument_ids"]},
        {"start_values_s", "starts_at_s"},
        {"end_values_s", "ends_at_s"},
        {"required_contact_values", "required_contacts"},
        {"planned_contact_values", "planned_contacts"},
        {"required_downlink_values_mb", "required_downlink_mb"},
        {"planned_downlink_values_mb", "planned_downlink_mb"},
        {"max_latency_values_s", "max_latency_s"},
        {"planned_latency_values_s", "planned_latency_s"},
        {"required_observation_values", "required_observations"},
        {"planned_observation_values", "planned_observations"},
        {"priorities", "priority"},
        {"latitude_values_deg", "latitude_deg"},
        {"longitude_values_deg", "longitude_deg"},
        {"minimum_elevation_values_deg", "minimum_elevation_deg"},
        {"source_activity_ids", ["source_activity_id", "source_activity_ids"]},
        {"missed_downlink_activity_ids",
         ["missed_downlink_activity_id", "missed_downlink_activity_ids"]},
        {"realized_statuses", "realized_status"},
        {"contact_results", "contact_result"},
        {"observation_success_factor_values", "observation_success_factor"},
        {"image_quality_score_values", "image_quality_score"},
        {"image_quality_statuses", "image_quality_status"},
        {"image_quality_sources", "image_quality_source"},
        {"cloud_cover_fraction_values", "cloud_cover_fraction"},
        {"blur_score_values", "blur_score"},
        {"quality_feedback_sources", "quality_feedback_source"},
        {"candidate_window_maps", ["candidate_windows"]},
        {"allowed_scenario_ids", ["allowed_scenario_ids"]},
        {"spacecraft_constraint_maps", ["spacecraft_constraints"]},
        {"coverage_objective_ids", "coverage_objective_id"},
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
