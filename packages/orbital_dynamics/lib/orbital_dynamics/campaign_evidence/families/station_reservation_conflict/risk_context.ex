defmodule OrbitalDynamics.CampaignEvidence.Families.StationReservationConflict.RiskContext do
  @moduledoc """
  The risk-context declaration of the station_reservation_conflict family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "station_reservation_conflict_",
      match: %{
        "feedback_scope" => "contact_allocation",
        "station_reservation_match_status" => :present
      },
      fields: [
        {"contact_ids", "contact_id"},
        {"source_activity_ids", ["source_activity_id", "source_activity_ids"]},
        {"ground_station_ids", "ground_station_id"},
        {"reservation_ids", "station_reservation_id"},
        {"reserved_by", "station_reserved_by"},
        {"statuses", "station_reservation_status"},
        {"expiration_statuses", "station_reservation_expiration_status"},
        {"match_statuses", "station_reservation_match_status"},
        {"expires_at_values_s", "station_reservation_expires_at_s"},
        {"derivation_reasons", ["derivation_reasons"]},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"trust_boundaries", "trust_boundary"}
      ]
    }
  end
end
