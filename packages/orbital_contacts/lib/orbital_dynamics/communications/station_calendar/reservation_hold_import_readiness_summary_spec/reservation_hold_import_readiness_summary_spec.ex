defmodule OrbitalDynamics.Communications.StationCalendar.ReservationHoldImportReadinessSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "station_reservation_hold_import_readiness_summary.v2",
    family: "station_reservation_hold_import_readiness_summary",
    version: 2,
    nested_contracts: ["station_reservation_report.v2"]

  schema_contract_field(description: nil)

  field(:model, :string,
    required: true,
    const: "artifact_only_station_reservation_hold_import_readiness_summary"
  )

  field(:source_artifact_type, enum(["station_reservation_report.v2"]), required: true)
  field(:reservation_hold_count, :integer, required: true, min: 0)

  field(
    :import_readiness_status,
    enum(["clear", "review_required"]),
    required: true
  )

  field(
    :import_classification,
    enum(
      {OrbitalDynamics.Communications.StationCalendar, :capabilities, [],
       :provider_counteroffer_import_classifications}
    ),
    required: true
  )

  field(:ready_for_import_count, :integer, required: true, min: 0)
  field(:review_required_before_import_count, :integer, required: true, min: 0)
  field(:no_import_required_count, :integer, required: true, min: 0)
  field(:reservation_hold_import_status_counts, map_of(integer(min: 0)), required: true)
  field(:reservation_hold_status_counts, map_of(integer(min: 0)), required: true)
  field(:reservation_hold_expiration_status_counts, map_of(integer(min: 0)), required: true)
  field(:required_import_action_counts, map_of(integer(min: 0)), required: true)
  field(:reservation_hold_ids, list_of(:stable_id), required: true)
  field(:reservation_hold_ids_by_import_status, map_of(list_of(:stable_id)), required: true)
  field(:reservation_hold_ids_by_expiration_status, map_of(list_of(:stable_id)), required: true)
  field(:reservation_hold_ids_by_status, map_of(list_of(:stable_id)), required: true)
  field(:reservation_hold_ids_by_reserved_by, map_of(list_of(:stable_id)), required: true)

  field(:reservation_hold_ids_by_required_import_action, map_of(list_of(:stable_id)),
    required: true
  )

  field(:reservation_hold_contact_ids_by_import_status, map_of(list_of(:stable_id)),
    required: true
  )

  field(:reservation_hold_contact_ids_by_expiration_status, map_of(list_of(:stable_id)),
    required: true
  )

  field(:review_contact_ids, list_of(:stable_id), required: true)

  field(
    :import_readiness_rows,
    list_of(
      nested(
        OrbitalDynamics.Communications.StationCalendar.ReservationHoldImportReadinessSummarySpec.ImportReadinessRows
      )
    ),
    required: true
  )

  field(:assumptions, :map, required: true)
  field(:source, :string)
  field(:reservation_hold_ids_by_direction, map_of(list_of(:stable_id)))

  field(
    :reservation_hold_ids_by_direction_and_ground_station_id,
    map_of(map_of(list_of(:stable_id)))
  )

  field(:reservation_hold_contact_ids_by_direction, map_of(list_of(:stable_id)))

  field(
    :reservation_hold_contact_ids_by_direction_and_ground_station_id,
    map_of(map_of(list_of(:stable_id)))
  )

  field(
    :model_limits,
    list_of(
      enum({OrbitalDynamics.Communications.StationCalendar, :capabilities, [], :known_limits})
    ),
    const:
      {:source,
       {OrbitalDynamics.Communications.StationCalendar, :capabilities, [], :known_limits}},
    const_message: "must match station calendar report model limits"
  )

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Communications.StationCalendar.Checks.semantics(
        [],
        path,
        artifact,
        "station_reservation_hold_import_readiness_summary.v2"
      )
end
