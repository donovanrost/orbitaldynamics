defmodule Orbital.Contacts.GroundNetwork.StationCalendar.PrecedenceSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "station_calendar_precedence_summary.v2",
    family: "station_calendar_precedence_summary",
    version: 2,
    nested_contracts: ["station_calendar_report.v2"]

  schema_contract_field(description: nil)

  field(:model, :string,
    required: true,
    const: "artifact_only_station_calendar_precedence_summary"
  )

  field(:source_artifact_type, enum(["station_calendar_report.v2"]), required: true)
  field(:affected_contact_count, :integer, required: true, min: 0)

  field(
    :precedence_review_status,
    enum(["clear", "review_required"]),
    required: true
  )

  field(:applied_availability_counts, map_of(integer(min: 0)), required: true)
  field(:overlap_availability_counts, map_of(integer(min: 0)), required: true)

  field(:affected_contact_ids_by_applied_availability, map_of(list_of(:stable_id)),
    required: true
  )

  field(:affected_contact_ids_by_overlap_availability, map_of(list_of(:stable_id)),
    required: true
  )

  field(:reserved_under_higher_precedence_contact_count, :integer, required: true, min: 0)
  field(:reserved_under_higher_precedence_contact_ids, list_of(:stable_id), required: true)

  field(
    :reserved_under_higher_precedence_contact_ids_by_applied_availability,
    map_of(list_of(:stable_id)),
    required: true
  )

  field(:unavailable_contact_ids, list_of(:stable_id), required: true)
  field(:reserved_overlap_contact_ids, list_of(:stable_id), required: true)
  field(:reduced_capacity_contact_ids, list_of(:stable_id), required: true)
  field(:assumptions, :map, required: true)
  field(:source, :string)

  field(
    :model_limits,
    list_of(
      enum({Orbital.Contacts.GroundNetwork.StationCalendar, :capabilities, [], :known_limits})
    ),
    const:
      {:source,
       {Orbital.Contacts.GroundNetwork.StationCalendar, :capabilities, [], :known_limits}},
    const_message: "must match station calendar report model limits"
  )

  field(:applied_status_counts, map_of(integer(min: 0)))
  field(:affected_contact_ids_by_applied_status, map_of(list_of(:stable_id)))

  field(
    :reserved_under_higher_precedence_contact_ids_by_applied_status,
    map_of(list_of(:stable_id))
  )

  field(:reserved_under_higher_precedence_reservation_ids, list_of(:stable_id))
  field(:reserved_under_higher_precedence_reservation_ids_by_status, map_of(list_of(:stable_id)))

  field(
    :reserved_under_higher_precedence_reservation_ids_by_reserved_by,
    map_of(list_of(:stable_id))
  )

  field(
    :reserved_under_higher_precedence_contact_ids_by_reservation_status,
    map_of(list_of(:stable_id))
  )

  field(:reserved_under_higher_precedence_contact_ids_by_reserved_by, map_of(list_of(:stable_id)))

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      Orbital.Contacts.GroundNetwork.StationCalendar.Checks.semantics(
        [],
        path,
        artifact,
        "station_calendar_precedence_summary.v2"
      )
end
