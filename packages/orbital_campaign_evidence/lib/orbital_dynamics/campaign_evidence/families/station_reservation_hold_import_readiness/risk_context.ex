defmodule OrbitalDynamics.CampaignEvidence.Families.StationReservationHoldImportReadiness.RiskContext do
  @moduledoc """
  The risk-context declaration of the station_reservation_hold_import_readiness family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "",
      match: [
        %{"station_reservation_hold_import_status" => :present},
        %{"station_reservation_hold_import_readiness_status" => :present},
        %{"source_station_reservation_hold_import_readiness_summary" => :present}
      ],
      fields: [
        {"station_reservation_hold_import_statuses", "station_reservation_hold_import_status"},
        {"station_reservation_hold_expiration_statuses", "station_reservation_expiration_status"},
        {"station_reservation_hold_import_readiness_summary_models",
         "station_reservation_hold_import_readiness_summary_model"},
        {"station_reservation_hold_import_readiness_sources",
         "station_reservation_hold_import_readiness_source"},
        {"station_reservation_hold_import_readiness_source_artifact_types",
         "station_reservation_hold_import_readiness_source_artifact_type"},
        {"station_reservation_hold_import_readiness_statuses",
         "station_reservation_hold_import_readiness_status"},
        {"station_reservation_hold_import_classifications",
         "station_reservation_hold_import_classification"},
        {"station_reservation_hold_count_values", "station_reservation_hold_count"},
        {"station_reservation_hold_ids", ["station_reservation_hold_ids"]},
        {"station_reservation_hold_ids_by_import_status",
         "station_reservation_hold_ids_by_import_status"},
        {"station_reservation_hold_ids_by_required_import_action",
         "station_reservation_hold_ids_by_required_import_action"},
        {"station_reservation_hold_ids_by_direction",
         "station_reservation_hold_ids_by_direction"},
        {"station_reservation_hold_ids_by_direction_and_ground_station_id",
         "station_reservation_hold_ids_by_direction_and_ground_station_id"},
        {"station_reservation_hold_contact_ids", "contact_id"},
        {"station_reservation_hold_contact_ids_by_import_status",
         "station_reservation_hold_contact_ids_by_import_status"},
        {"station_reservation_hold_contact_ids_by_expiration_status",
         "station_reservation_hold_contact_ids_by_expiration_status"},
        {"station_reservation_hold_contact_ids_by_direction",
         "station_reservation_hold_contact_ids_by_direction"},
        {"station_reservation_hold_contact_ids_by_direction_and_ground_station_id",
         "station_reservation_hold_contact_ids_by_direction_and_ground_station_id"},
        {"station_reservation_hold_import_status_count_maps",
         "station_reservation_hold_import_status_counts"},
        {"station_reservation_hold_required_import_action_count_maps",
         "station_reservation_hold_required_import_action_counts"},
        {"station_reservation_hold_import_execution_boundaries",
         "station_reservation_hold_import_execution_boundary"},
        {"station_reservation_hold_provider_write_values",
         "station_reservation_hold_provider_write"},
        {"station_reservation_hold_scheduler_write_values",
         "station_reservation_hold_scheduler_write"},
        {"station_reservation_hold_reservation_acceptance_values",
         "station_reservation_hold_reservation_acceptance"},
        {"station_reservation_hold_feedback_sources", "feedback_source"},
        {"station_reservation_hold_feedback_scopes", "feedback_scope"},
        {"station_reservation_hold_trust_boundaries", "trust_boundary"},
        {"source_station_reservation_hold_import_readiness_summaries",
         "source_station_reservation_hold_import_readiness_summary"}
      ]
    }
  end
end
