defmodule OrbitalDynamics.CampaignEvidence.Families.ScoreTerm.RiskContext do
  @moduledoc """
  The risk-context declaration of the score_term family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "score_term_pressure_",
      match: %{"feedback_scope" => "score_term"},
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"objective_ids", "objective_id"},
        {"objective_types", "objective_type"},
        {"latency_objective_values", "latency_objective"},
        {"target_ids", "target_id"},
        {"scenario_ids", "scenario_id"},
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
        {"keys", "score_term_key"},
        {"values", "score_term_value"},
        {"timeline_score_values", "timeline_score"},
        {"score_term_maps", "score_terms"},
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
