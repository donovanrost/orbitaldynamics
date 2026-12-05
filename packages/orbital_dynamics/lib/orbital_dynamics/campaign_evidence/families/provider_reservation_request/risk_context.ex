defmodule OrbitalDynamics.CampaignEvidence.Families.ProviderReservationRequest.RiskContext do
  @moduledoc """
  The risk-context declaration of the provider_reservation_request family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "provider_reservation_request_",
      match: [
        %{"feedback_scope" => "contact_allocation_provider_reservation_request"},
        %{"type" => "provider_reservation_request_review"}
      ],
      fields: [
        {"contact_ids", "contact_id"},
        {"source_activity_ids", ["source_activity_id", "source_activity_ids"]},
        {"ground_station_ids", "ground_station_id"},
        {"directions", "direction"},
        {"station_reservation_ids", "station_reservation_id"},
        {"station_reserved_by", "station_reserved_by"},
        {"station_reservation_statuses", "station_reservation_status"},
        {"station_reservation_expiration_statuses", "station_reservation_expiration_status"},
        {"station_reservation_match_statuses", "station_reservation_match_status"},
        {"statuses", "provider_reservation_request_status"},
        {"row_scopes", "provider_reservation_row_scope"},
        {"required_operator_actions", "required_operator_action"},
        {"assumption_maps", "assumptions"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"trust_boundaries", "trust_boundary"}
      ]
    }
  end
end
