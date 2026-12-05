defmodule OrbitalDynamics.CampaignEvidence.Families.RelayDataPath.RiskContext do
  @moduledoc """
  The risk-context declaration of the relay_data_path family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "relay_data_path_",
      match: %{["type", "risk_type"] => "relay_data_path_pressure"},
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"ground_station_ids", "ground_station_id"},
        {"route_ids", ["route_id", "route_ids"]},
        {"source_spacecraft_ids", ["source_spacecraft_id", "source_spacecraft_ids"]},
        {"relay_spacecraft_ids", ["relay_spacecraft_ids"]},
        {"relay_chain_spacecraft_ids", ["relay_chain_spacecraft_ids"]},
        {"relay_hop_count_values", "relay_hop_count"},
        {"ground_downlink_contact_ids",
         ["ground_downlink_contact_id", "ground_downlink_contact_ids"]},
        {"custody_statuses", "custody_status"},
        {"latency_values_s", "latency_s"},
        {"latency_limit_values_s", "latency_limit_s"},
        {"latency_statuses", "latency_status"},
        {"risk_statuses", "risk_status"},
        {"risk_reasons", ["risk_reasons"]},
        {"product_ids", ["product_ids"]},
        {"collection_ids", ["collection_ids"]},
        {"route_count_values", "route_count"},
        {"relay_route_count_values", "relay_route_count"},
        {"direct_downlink_route_count_values", "direct_downlink_route_count"},
        {"custody_status_count_maps", "custody_status_counts"},
        {"latency_status_count_maps", "latency_status_counts"},
        {"risk_status_count_maps", "risk_status_counts"},
        {"route_ids_by_custody_status", "route_ids_by_custody_status"},
        {"route_ids_by_latency_status", "route_ids_by_latency_status"},
        {"route_ids_by_risk_status", "route_ids_by_risk_status"},
        {"route_ids_by_ground_station_id", "route_ids_by_ground_station_id"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"feedback_keys", "feedback_key"},
        {"trust_boundaries", "trust_boundary"},
        {"derivation_reasons", ["derivation_reasons"]},
        {"assumption_maps", "assumptions"}
      ]
    }
  end
end
