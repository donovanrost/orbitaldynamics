defmodule Orbital.Contacts.GroundNetwork.ContactFilter.ReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "contact_filter_report.v2",
    family: "contact_filter_report",
    version: 2,
    nested_contracts: []

  alias Orbital.Contacts.GroundNetwork.ContactFilter
  alias Orbital.Contacts.GroundNetwork.ContactFilter.ReportSpec.ContactCapacityValuePaths
  alias Orbital.Contacts.GroundNetwork.ContactFilter.ReportSpec.SuppressedCandidates
  alias Orbital.Resources.Contracts.FilterReportCountContracts

  @assumptions {ContactFilter, :capability_assumptions, []}
  @model_limits {ContactFilter, :capabilities, [], :known_limits}

  schema_contract_field()
  field(:model, :string, required: true, const: "thin_ground_network_availability_filter")
  field(:input_candidate_count, :integer, required: true, min: 0)
  field(:kept_candidate_count, :integer, required: true, min: 0)
  field(:suppressed_candidate_count, :integer, required: true, min: 0)
  field(:suppressed_candidates, list_of(nested(SuppressedCandidates)), required: true)
  field(:policy, :map)

  field(:model_limits, list_of(enum(@model_limits)),
    const: {:source, @model_limits},
    const_message: "must match contact filter report model limits"
  )

  field :assumptions, :object do
    field(:execution_boundary, :string,
      required: true,
      const: "artifact_only_no_provider_reservation_or_schedule_mutation"
    )

    field(:operator_authority, :string, required: true, const: "not_granted_by_filter")

    field(:contact_capacity_value_paths, list_of(nested(ContactCapacityValuePaths)),
      const: {:source, @assumptions, "contact_capacity_value_paths"},
      const_message: "must match ContactFilter contact capacity value paths"
    )

    field(:provider_direction_aliases, map_of(:string),
      const: {:source, @assumptions, "provider_direction_aliases"},
      const_message: "must match ContactFilter provider direction aliases"
    )

    field(:station_availability_precedence, map_of(integer(min: 0)),
      const: {:source, @assumptions, "station_availability_precedence"},
      const_message: "must match ContactFilter station availability precedence"
    )

    field(:station_capacity_value_paths, list_of(nested(ContactCapacityValuePaths)),
      const: {:source, @assumptions, "station_capacity_value_paths"},
      const_message: "must match ContactFilter station capacity value paths"
    )

    field(
      :station_unavailable_aliases,
      list_of(enum({ContactFilter, :capability_assumptions, [], "station_unavailable_aliases"})),
      const: {:source, @assumptions, "station_unavailable_aliases"},
      const_message: "must match ContactFilter station unavailable aliases"
    )

    field(
      :suppressed_directions,
      list_of(enum({ContactFilter, :capability_assumptions, [], "suppressed_directions"})),
      const: {:source, @assumptions, "suppressed_directions"},
      const_message: "must match ContactFilter suppressed directions"
    )

    field(
      :suppression_reasons,
      list_of(enum({ContactFilter, :capability_assumptions, [], "suppression_reasons"})),
      const: {:source, @assumptions, "suppression_reasons"},
      const_message: "must match ContactFilter suppression reasons"
    )
  end

  field(:invalid_contact_input_count, :integer, min: 0)
  field(:invalid_contact_input_ids, list_of(:stable_id))
  field(:suppression_reason_counts, map_of(integer(min: 0)))
  field(:suppressed_candidate_ids_by_reason, map_of(list_of(:string)))

  field(:station_calendar_trust_boundary_status_counts, map_of(integer(min: 0)),
    keys: ["declared", "missing", "untrusted"]
  )

  field(
    :suppressed_candidate_ids_by_station_calendar_trust_boundary_status,
    map_of(list_of(:string))
  )

  field(:station_reservation_match_status_counts, map_of(integer(min: 0)))
  field(:suppressed_candidate_ids_by_reservation_match_status, map_of(list_of(:string)))
  field(:duplicate_suppressed_candidate_row_count, :integer, min: 0)
  field(:duplicate_suppressed_candidate_id_count, :integer, min: 0)

  # Counts and row-derived indexes must agree with the suppressed candidates.
  def semantic_checks(report, path),
    do:
      [] |> FilterReportCountContracts.validate_counts(path, report, "contact") |> Enum.reverse()
end
