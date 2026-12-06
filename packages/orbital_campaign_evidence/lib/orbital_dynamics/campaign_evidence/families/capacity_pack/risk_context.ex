defmodule OrbitalDynamics.CampaignEvidence.Families.CapacityPack.RiskContext do
  @moduledoc """
  The risk-context declaration of the capacity_pack family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "capacity_pack_risk_",
      match: [
        %{"feedback_scope" => "contact_contention_resolution"},
        %{"capacity_pack_group_id" => :present}
      ],
      fields: [
        {"contact_ids", "contact_id"},
        {"source_activity_ids", ["source_activity_id", "source_activity_ids"]},
        {"ground_station_ids", "ground_station_id"},
        {"group_ids", "capacity_pack_group_id"},
        {"statuses", "capacity_pack_status"},
        {"capacity_fraction_values", "capacity_pack_capacity_fraction"},
        {"used_fraction_values", "capacity_pack_used_fraction"},
        {"unused_fraction_values", "capacity_pack_unused_fraction"},
        {"required_capacity_fraction_values", "required_capacity_fraction"},
        {"required_capacity_fraction_sources", "required_capacity_fraction_source"},
        {"derivation_reasons", ["derivation_reasons"]},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"trust_boundaries", "trust_boundary"}
      ]
    }
  end
end
