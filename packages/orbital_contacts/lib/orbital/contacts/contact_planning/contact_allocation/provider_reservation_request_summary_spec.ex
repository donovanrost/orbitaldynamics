defmodule Orbital.Contacts.ContactPlanning.ContactAllocation.ProviderReservationRequestSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "contact_allocation_provider_reservation_request_summary.v2",
    family: "contact_allocation_provider_reservation_request_summary",
    version: 2,
    nested_contracts: ["contact_allocation_report.v2"]

  schema_contract_field(description: nil)

  field(:model, :string,
    required: true,
    const: "artifact_only_contact_allocation_provider_reservation_request_summary"
  )

  field(:source_artifact_type, enum(["contact_allocation_report.v2"]), required: true)
  field(:input_contact_count, :integer, required: true, min: 0)
  field(:provider_reservation_candidate_contact_count, :integer, required: true, min: 0)
  field(:provider_reservation_request_contact_count, :integer, required: true, min: 0)
  field(:provider_reservation_review_contact_count, :integer, required: true, min: 0)
  field(:provider_reservation_no_request_contact_count, :integer, required: true, min: 0)

  field(
    :provider_reservation_request_status,
    enum(
      {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [],
       :provider_reservation_request_statuses}
    ),
    required: true
  )

  field(:provider_reservation_request_contact_ids, list_of(:stable_id), required: true)
  field(:provider_reservation_review_contact_ids, list_of(:stable_id), required: true)
  field(:provider_reservation_no_request_contact_ids, list_of(:stable_id), required: true)

  field(
    :provider_reservation_request_contact_ids_by_ground_station_id,
    map_of(list_of(:stable_id)),
    required: true
  )

  field(
    :provider_reservation_review_contact_ids_by_ground_station_id,
    map_of(list_of(:stable_id)),
    required: true
  )

  field(:provider_reservation_request_contact_ids_by_match_status, map_of(list_of(:stable_id)),
    required: true,
    keys: ["matched", "owner_matched"]
  )

  field(:provider_reservation_review_contact_ids_by_match_status, map_of(list_of(:stable_id)),
    required: true,
    keys: ["matched", "owner_matched", "overlap"]
  )

  field(:provider_reservation_request_ids_by_match_status, map_of(list_of(:stable_id)),
    required: true,
    keys: ["matched", "owner_matched"]
  )

  field(:provider_reservation_review_ids_by_match_status, map_of(list_of(:stable_id)),
    required: true,
    keys: ["matched", "owner_matched", "overlap"]
  )

  field(
    :rows,
    list_of(nested(Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec.Rows)),
    required: true
  )

  field(
    :provider_reservation_request_rows,
    list_of(nested(Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec.Rows)),
    required: true
  )

  field(
    :provider_reservation_review_rows,
    list_of(nested(Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec.Rows)),
    required: true
  )

  field :assumptions, :object, required: true do
    field(:execution_boundary, :string,
      required: true,
      const: "artifact_only_no_provider_reservation_or_schedule_mutation"
    )

    field(:source, :string, required: true, const: "contact_allocation_report.v2")

    field(:provider_reservation_execution, :string,
      required: true,
      const: "not_performed_by_summary"
    )

    field(:operator_authority, :string,
      required: true,
      const: "not_granted_by_provider_reservation_request_summary"
    )

    field(:provider_direction_aliases, map_of(:string),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [],
          :provider_direction_aliases}},
      const_message: "must match ContactAllocation provider direction aliases"
    )

    field(
      :provider_reservation_request_statuses,
      list_of(
        enum(
          {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [],
           :provider_reservation_request_statuses}
        )
      ),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [],
          :provider_reservation_request_statuses}},
      const_message: "must match ContactAllocation provider reservation request statuses"
    )

    field(
      :station_reservation_match_statuses,
      list_of(
        enum(
          {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [],
           :station_reservation_match_statuses}
        )
      ),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [],
          :station_reservation_match_statuses}},
      const_message: "must match ContactAllocation station reservation match statuses"
    )
  end

  field(:source, :string)
  field(:provider_reservation_no_request_contact_ids_by_direction, map_of(list_of(:stable_id)))
  field(:provider_reservation_request_contact_ids_by_direction, map_of(list_of(:stable_id)))
  field(:provider_reservation_review_contact_ids_by_direction, map_of(list_of(:stable_id)))

  field(
    :provider_reservation_no_request_contact_ids_by_direction_and_ground_station_id,
    map_of(map_of(list_of(:stable_id)))
  )

  field(
    :provider_reservation_request_contact_ids_by_direction_and_ground_station_id,
    map_of(map_of(list_of(:stable_id)))
  )

  field(
    :provider_reservation_review_contact_ids_by_direction_and_ground_station_id,
    map_of(map_of(list_of(:stable_id)))
  )

  field(
    :model_limits,
    list_of(
      enum({Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [], :known_limits})
    ),
    const:
      {:source,
       {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [], :known_limits}},
    const_message: "must match contact allocation model limits"
  )

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.semantics(
        [],
        path,
        artifact,
        "contact_allocation_provider_reservation_request_summary.v2"
      )
end
