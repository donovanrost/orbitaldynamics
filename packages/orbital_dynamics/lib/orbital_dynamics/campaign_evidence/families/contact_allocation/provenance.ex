defmodule OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.Provenance do
  @moduledoc false
  # Replays a candidate refresh's contact allocation source report summary: the
  # allocation outcomes, capacity pack, station pressure, reservation conflict,
  # station reservation and provider reservation request fields it records, with
  # their counts, contact ids and routes correlated, and the branch-local pressure
  # they imply.

  alias OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.Summary.{
    BlockedInputIdentityCorrelation,
    CountMapCorrelation,
    DirectionRouting,
    OutcomeIdentityCorrelation,
    ReasonIdentityCorrelation,
    ReservationConflictCorrelation,
    ResourceBlockingCorrelation,
    ReviewIdentityCorrelation,
    RowCountCorrelation,
    StationPressureReviewCorrelation,
    StationPressureRoutingCorrelation
  }

  alias Orbital.Lineage.Project
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [merge_nested_string_list_maps: 1]

  # Copied fields are declared as {field, how}: `:map` defaults to `%{}`, `:value`
  # as-is, `:fraction` numeric defaulting to 0.0, `:number` numeric, `:count` a
  # summary integer with 0 as nil.
  @capacity_pack_fields [
    {"capacity_pack_status_counts", :map},
    {"capacity_pack_contact_status_counts", :map},
    {"capacity_pack_required_capacity_fraction", :fraction},
    {"capacity_pack_selected_required_capacity_fraction", :fraction},
    {"capacity_pack_deferred_required_capacity_fraction", :fraction},
    {"capacity_pack_required_capacity_fraction_by_status", :map},
    {"capacity_pack_required_capacity_fraction_by_ground_station", :map},
    {"capacity_pack_selected_required_capacity_fraction_by_ground_station", :map},
    {"capacity_pack_deferred_required_capacity_fraction_by_ground_station", :map},
    {"capacity_pack_required_capacity_fraction_by_direction", :map},
    {"capacity_pack_selected_required_capacity_fraction_by_direction", :map},
    {"capacity_pack_deferred_required_capacity_fraction_by_direction", :map},
    {"capacity_pack_selected_contact_ids_by_ground_station", :map},
    {"capacity_pack_deferred_contact_ids_by_ground_station", :map},
    {"capacity_pack_contact_ids_by_ground_station", :map},
    {"capacity_pack_selected_contact_ids_by_direction", :map},
    {"capacity_pack_deferred_contact_ids_by_direction", :map},
    {"capacity_pack_contact_ids_by_direction", :map},
    {"capacity_pack_contact_ids_by_status", :map},
    {"reduced_capacity_pack_group_count", :count},
    {"reduced_capacity_pack_status_counts", :value},
    {"capacity_pack_group_ids", :value},
    {"capacity_pack_group_ids_by_status", :value},
    {"required_capacity_fraction_source_counts", :map},
    {"required_capacity_fraction_contact_ids_by_source", :map},
    {"reduced_capacity_packed_contact_ids", :value},
    {"reduced_capacity_deferred_contact_ids", :value}
  ]

  @capacity_pack_pressure_maps ~w(
    capacity_pack_required_capacity_fraction_by_status
    capacity_pack_required_capacity_fraction_by_ground_station
    capacity_pack_selected_required_capacity_fraction_by_ground_station
    capacity_pack_deferred_required_capacity_fraction_by_ground_station
    capacity_pack_required_capacity_fraction_by_direction
    capacity_pack_selected_required_capacity_fraction_by_direction
    capacity_pack_deferred_required_capacity_fraction_by_direction
    capacity_pack_selected_contact_ids_by_ground_station
    capacity_pack_deferred_contact_ids_by_ground_station
    capacity_pack_contact_ids_by_ground_station
    capacity_pack_selected_contact_ids_by_direction
    capacity_pack_deferred_contact_ids_by_direction
    capacity_pack_contact_ids_by_direction
    capacity_pack_contact_ids_by_status
    reduced_capacity_pack_status_counts
    capacity_pack_group_ids_by_status
    required_capacity_fraction_source_counts
    required_capacity_fraction_contact_ids_by_source
  )

  @station_pressure_maps ~w(
    station_pressure_ground_station_counts station_pressure_contact_ids_by_ground_station
    station_pressure_availability_counts station_pressure_contact_ids_by_availability
    station_pressure_precedence_availability_counts
    station_pressure_contact_ids_by_precedence_availability
    station_pressure_precedence_rank_counts station_pressure_contact_ids_by_precedence_rank
    station_pressure_status_counts station_pressure_contact_ids_by_status
  )

  @station_pressure_direction_maps ~w(
    station_pressure_direction_counts station_pressure_contact_ids_by_direction
    station_pressure_contact_ids_by_direction_and_ground_station
  )

  @reservation_conflict_fields ~w(
    reservation_conflict_contact_ids reservation_conflict_match_status_counts
    reservation_conflict_contact_ids_by_match_status
    reservation_conflict_reservation_ids_by_match_status reservation_conflict_direction_counts
    reservation_conflict_contact_ids_by_direction
    reservation_conflict_contact_ids_by_direction_and_ground_station
  )

  @station_reservation_fields [
    {"station_reservation_match_status_counts", :value},
    {"station_reservation_contact_ids_by_match_status", :value},
    {"station_reservation_ids_by_match_status", :value},
    {"station_reservation_status_counts", :value},
    {"station_reserved_by_counts", :value},
    {"station_reservation_ids", :value},
    {"station_reservation_contact_ids_by_status", :value},
    {"station_reservation_contact_ids_by_reserved_by", :value},
    {"station_reservation_ids_by_status", :value},
    {"station_reservation_ids_by_reserved_by", :value},
    {"station_reservation_expires_at_s", :value},
    {"station_reservation_expiration_now_s", :number},
    {"station_reservation_expiration_status_counts", :value},
    {"station_reservation_active_contact_count", :count},
    {"station_reservation_expired_contact_count", :count},
    {"station_reservation_declared_expiration_contact_count", :count},
    {"station_reservation_missing_expiration_contact_count", :count},
    {"earliest_station_reservation_expires_at_s", :number},
    {"station_reservation_contact_ids_by_expiration_status", :value},
    {"station_reservation_ids_by_expiration_status", :value}
  ]

  @station_reservation_pressure_maps ~w(
    station_reservation_match_status_counts station_reservation_contact_ids_by_match_status
    station_reservation_ids_by_match_status station_reservation_status_counts
    station_reserved_by_counts station_reservation_contact_ids_by_status
    station_reservation_contact_ids_by_reserved_by station_reservation_ids_by_status
    station_reservation_ids_by_reserved_by station_reservation_expiration_status_counts
    station_reservation_contact_ids_by_expiration_status
    station_reservation_ids_by_expiration_status
  )

  @provider_reservation_maps ~w(
    provider_reservation_request_status_counts
    provider_reservation_request_contact_ids_by_ground_station
    provider_reservation_review_contact_ids_by_ground_station
    provider_reservation_no_request_contact_ids_by_direction
    provider_reservation_request_contact_ids_by_direction
    provider_reservation_review_contact_ids_by_direction
    provider_reservation_no_request_contact_ids_by_direction_and_ground_station
    provider_reservation_request_contact_ids_by_direction_and_ground_station
    provider_reservation_review_contact_ids_by_direction_and_ground_station
    provider_reservation_request_contact_ids_by_match_status
    provider_reservation_review_contact_ids_by_match_status
    provider_reservation_request_ids_by_match_status
    provider_reservation_review_ids_by_match_status
  )

  @provider_reservation_fields [
                                 {"provider_reservation_candidate_contact_count", :count},
                                 {"provider_reservation_request_contact_count", :count},
                                 {"provider_reservation_review_contact_count", :count},
                                 {"provider_reservation_no_request_contact_count", :count},
                                 {"provider_reservation_request_summary_schema_contract", :value},
                                 {"provider_reservation_request_contact_ids", :value},
                                 {"provider_reservation_review_contact_ids", :value},
                                 {"provider_reservation_no_request_contact_ids", :value}
                               ] ++ Enum.map(@provider_reservation_maps, &{&1, :value})

  @schema_contract_fields ~w(
    contact_allocation_summary_schema_contract station_pressure_summary_schema_contract
    reservation_conflict_summary_schema_contract capacity_pack_summary_schema_contract
  )

  # Contact id fields the contact counts are taken from: {id lists, flat id maps,
  # nested id maps}, with the summary count field used when none is present.
  @capacity_pack_contact_id_maps ~w(
    capacity_pack_contact_ids_by_ground_station_id capacity_pack_contact_ids_by_ground_station
    capacity_pack_contact_ids_by_direction capacity_pack_contact_ids_by_status
    capacity_pack_selected_contact_ids_by_ground_station_id
    capacity_pack_selected_contact_ids_by_ground_station
    capacity_pack_selected_contact_ids_by_direction
    capacity_pack_deferred_contact_ids_by_ground_station_id
    capacity_pack_deferred_contact_ids_by_ground_station
    capacity_pack_deferred_contact_ids_by_direction
    required_capacity_fraction_contact_ids_by_source
  )

  @station_pressure_contact_ids {
    ~w(station_pressure_contact_ids),
    ~w(
      station_pressure_contact_ids_by_ground_station_id station_pressure_contact_ids_by_ground_station
      station_pressure_contact_ids_by_availability
      station_pressure_contact_ids_by_precedence_availability
      station_pressure_contact_ids_by_precedence_rank station_pressure_contact_ids_by_status
      station_pressure_contact_ids_by_direction
    ),
    ~w(
      station_pressure_contact_ids_by_direction_and_ground_station_id
      station_pressure_contact_ids_by_direction_and_ground_station
    )
  }

  @reservation_conflict_contact_ids {
    ~w(reservation_conflict_contact_ids),
    ~w(reservation_conflict_contact_ids_by_match_status reservation_conflict_contact_ids_by_direction),
    ~w(
      reservation_conflict_contact_ids_by_direction_and_ground_station_id
      reservation_conflict_contact_ids_by_direction_and_ground_station
    )
  }

  @family "contact_allocation_report"

  @pressure_flags ~w(
    branch_local_contact_allocation_pressure branch_local_blocked_allocation_pressure
    branch_local_deferred_allocation_pressure branch_local_station_pressure
    branch_local_capacity_pack_pressure branch_local_reservation_conflict_pressure
    branch_local_station_reservation_pressure branch_local_provider_reservation_request_pressure
  )

  # Fields are declared as {suffix, operation, source field} and computed in this
  # order. Besides the SourceReportProjection operations:
  #
  #   * `:merge_string_key_count_maps` - like `:merge_count_maps`, with string keys
  #   * `:merge_numeric_lists` - numbers merged into a sorted, de-duplicated list
  #   * `:merge_string_list_map_fields` / `:merge_nested_string_list_map_fields` -
  #     `:merge_string_list_maps` / `:merge_nested_string_list_maps` over a list of
  #     fields; unlike the projection's nested merge, an entry that is not a
  #     `{key, value}` pair raises (as it always has here) instead of being skipped
  #   * `:contact_count` - `Summary.contact_count/2` of the family summary for the
  #     contact kind given as source field, as a non-negative count
  #
  # Correlated groups (allocation, station pressure, reservation conflicts) use the
  # source field name as suffix and are correlated before they are prefixed.
  @projection_identity_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"source_summary_model_counts", :merge_string_key_count_maps, "source_summary_model_counts"},
    {"source_summary_schema_contract_counts", :merge_string_key_count_maps,
     "source_summary_schema_contract_counts"},
    {"source_artifact_type_counts", :merge_string_key_count_maps, "source_artifact_type_counts"}
  ]

  @projection_capacity_pack_fields [
    {"capacity_pack_required_capacity_fraction", :numeric_sum,
     "capacity_pack_required_capacity_fraction"},
    {"capacity_pack_selected_required_capacity_fraction", :numeric_sum,
     "capacity_pack_selected_required_capacity_fraction"},
    {"capacity_pack_deferred_required_capacity_fraction", :numeric_sum,
     "capacity_pack_deferred_required_capacity_fraction"},
    {"capacity_pack_required_capacity_fraction_by_status", :merge_numeric_maps,
     "capacity_pack_required_capacity_fraction_by_status"},
    {"capacity_pack_required_capacity_fraction_by_ground_station", :merge_numeric_maps,
     "capacity_pack_required_capacity_fraction_by_ground_station"},
    {"capacity_pack_required_capacity_fraction_by_direction", :merge_numeric_maps,
     "capacity_pack_required_capacity_fraction_by_direction"},
    {"capacity_pack_selected_required_capacity_fraction_by_ground_station", :merge_numeric_maps,
     "capacity_pack_selected_required_capacity_fraction_by_ground_station"},
    {"capacity_pack_selected_required_capacity_fraction_by_direction", :merge_numeric_maps,
     "capacity_pack_selected_required_capacity_fraction_by_direction"},
    {"capacity_pack_deferred_required_capacity_fraction_by_ground_station", :merge_numeric_maps,
     "capacity_pack_deferred_required_capacity_fraction_by_ground_station"},
    {"capacity_pack_deferred_required_capacity_fraction_by_direction", :merge_numeric_maps,
     "capacity_pack_deferred_required_capacity_fraction_by_direction"},
    {"capacity_pack_selected_contact_ids_by_ground_station", :merge_string_list_maps,
     "capacity_pack_selected_contact_ids_by_ground_station"},
    {"capacity_pack_selected_contact_ids_by_direction", :merge_string_list_maps,
     "capacity_pack_selected_contact_ids_by_direction"},
    {"capacity_pack_deferred_contact_ids_by_ground_station", :merge_string_list_maps,
     "capacity_pack_deferred_contact_ids_by_ground_station"},
    {"capacity_pack_deferred_contact_ids_by_direction", :merge_string_list_maps,
     "capacity_pack_deferred_contact_ids_by_direction"},
    {"capacity_pack_contact_ids_by_ground_station", :merge_string_list_maps,
     "capacity_pack_contact_ids_by_ground_station"},
    {"capacity_pack_contact_ids_by_direction", :merge_string_list_maps,
     "capacity_pack_contact_ids_by_direction"},
    {"capacity_pack_contact_ids_by_status", :merge_string_list_maps,
     "capacity_pack_contact_ids_by_status"},
    {"capacity_pack_status_counts", :merge_string_key_count_maps, "capacity_pack_status_counts"},
    {"capacity_pack_contact_status_counts", :merge_string_key_count_maps,
     "capacity_pack_contact_status_counts"},
    {"capacity_pack_contact_count",
     {:mfa, __MODULE__, :projected_contact_count, [:capacity_pack]}, nil},
    {"reduced_capacity_pack_group_count", :count, "reduced_capacity_pack_group_count"},
    {"reduced_capacity_pack_status_counts", :merge_string_key_count_maps,
     "reduced_capacity_pack_status_counts"},
    {"capacity_pack_group_ids", :merge_string_lists, "capacity_pack_group_ids"},
    {"capacity_pack_group_ids_by_status", :merge_string_list_maps,
     "capacity_pack_group_ids_by_status"},
    {"required_capacity_fraction_source_counts", :merge_string_key_count_maps,
     "required_capacity_fraction_source_counts"},
    {"required_capacity_fraction_contact_ids_by_source", :merge_string_list_maps,
     "required_capacity_fraction_contact_ids_by_source"},
    {"reduced_capacity_packed_contact_ids", :merge_string_lists,
     "reduced_capacity_packed_contact_ids"},
    {"reduced_capacity_deferred_contact_ids", :merge_string_lists,
     "reduced_capacity_deferred_contact_ids"}
  ]

  @projection_resource_blocking_fields [
    {"resource_blocking_dimension_counts", :merge_string_key_count_maps},
    {"resource_blocked_contact_ids_by_blocking_dimension", :merge_string_list_maps},
    {"resource_blocked_contact_ids_by_spacecraft", :merge_string_list_maps},
    {"resource_blocked_contact_ids", :merge_string_lists}
  ]

  @projection_allocation_output_fields ~w(
    blocked_row_count deferred_row_count allocation_status_counts
    effective_allocation_status_counts allocation_reason_counts direction_counts
    contact_ids_by_direction direction_routing
    allocated_contact_count allocated_contact_ids allocated_contact_ids_by_ground_station
    returned_allocated_contact_count returned_allocated_contact_ids
    returned_allocated_contact_ids_by_ground_station
    deferred_contact_count deferred_contact_ids deferred_contact_ids_by_ground_station
    blocked_contact_count blocked_contact_ids blocked_contact_ids_by_ground_station
    policy_blocked_allocated_contact_count policy_blocked_contact_ids
    policy_blocked_contact_ids_by_ground_station
    invalid_contact_input_count duplicate_contact_id_count invalid_contact_input_ids
    status_blocked_contact_count status_blocked_contact_ids
    resource_blocked_contact_count resource_blocked_contact_ids
    resource_blocking_dimension_counts resource_blocked_contact_ids_by_blocking_dimension
    resource_blocked_contact_ids_by_spacecraft contact_ids_by_allocation_reason
    review_contact_ids
  )

  @projection_station_pressure_review_fields [
    {"station_pressure_review_contact_count",
     {:mfa, __MODULE__, :projected_contact_count, [:station_pressure_review]}, nil},
    {"station_pressure_review_contact_ids", :merge_string_lists,
     "station_pressure_review_contact_ids"}
  ]

  @projection_station_pressure_routing_fields [
    {"station_pressure_contact_count",
     {:mfa, __MODULE__, :projected_contact_count, [:station_pressure]}, nil},
    {"station_pressure_contact_ids", :merge_string_lists, "station_pressure_contact_ids"},
    {"station_pressure_ground_station_counts", :merge_string_key_count_maps,
     "station_pressure_ground_station_counts"},
    {"station_pressure_contact_ids_by_ground_station", :merge_string_list_map_fields,
     [
       "station_pressure_contact_ids_by_ground_station_id",
       "station_pressure_contact_ids_by_ground_station"
     ]},
    {"station_pressure_availability_counts", :merge_string_key_count_maps,
     "station_pressure_availability_counts"},
    {"station_pressure_contact_ids_by_availability", :merge_string_list_maps,
     "station_pressure_contact_ids_by_availability"},
    {"station_pressure_precedence_availability_counts", :merge_string_key_count_maps,
     "station_pressure_precedence_availability_counts"},
    {"station_pressure_contact_ids_by_precedence_availability", :merge_string_list_maps,
     "station_pressure_contact_ids_by_precedence_availability"},
    {"station_pressure_precedence_rank_counts", :merge_string_key_count_maps,
     "station_pressure_precedence_rank_counts"},
    {"station_pressure_contact_ids_by_precedence_rank", :merge_string_list_maps,
     "station_pressure_contact_ids_by_precedence_rank"},
    {"station_pressure_status_counts", :merge_string_key_count_maps,
     "station_pressure_status_counts"},
    {"station_pressure_contact_ids_by_status", :merge_string_list_maps,
     "station_pressure_contact_ids_by_status"},
    {"station_pressure_direction_counts", :merge_string_key_count_maps,
     "station_pressure_direction_counts"},
    {"station_pressure_contact_ids_by_direction", :merge_string_list_maps,
     "station_pressure_contact_ids_by_direction"},
    {"station_pressure_contact_ids_by_direction_and_ground_station",
     :merge_nested_string_list_map_fields,
     [
       "station_pressure_contact_ids_by_direction_and_ground_station",
       "station_pressure_contact_ids_by_direction_and_ground_station_id"
     ]}
  ]

  @projection_station_reservation_fields [
    {"station_reservation_match_status_counts", :merge_string_key_count_maps,
     "station_reservation_match_status_counts"},
    {"station_reservation_contact_ids_by_match_status", :merge_string_list_maps,
     "station_reservation_contact_ids_by_match_status"},
    {"station_reservation_ids_by_match_status", :merge_string_list_maps,
     "station_reservation_ids_by_match_status"},
    {"station_reservation_status_counts", :merge_string_key_count_maps,
     "station_reservation_status_counts"},
    {"station_reserved_by_counts", :merge_string_key_count_maps, "station_reserved_by_counts"},
    {"station_reservation_ids", :merge_string_lists, "station_reservation_ids"},
    {"station_reservation_contact_ids_by_status", :merge_string_list_maps,
     "station_reservation_contact_ids_by_status"},
    {"station_reservation_contact_ids_by_reserved_by", :merge_string_list_maps,
     "station_reservation_contact_ids_by_reserved_by"},
    {"station_reservation_ids_by_status", :merge_string_list_maps,
     "station_reservation_ids_by_status"},
    {"station_reservation_ids_by_reserved_by", :merge_string_list_maps,
     "station_reservation_ids_by_reserved_by"},
    {"station_reservation_expires_at_s", :merge_numeric_lists,
     "station_reservation_expires_at_s"},
    {"station_reservation_expiration_now_s", :numeric_min,
     "station_reservation_expiration_now_s"},
    {"station_reservation_expiration_status_counts", :merge_string_key_count_maps,
     "station_reservation_expiration_status_counts"},
    {"station_reservation_active_contact_count", :count,
     "station_reservation_active_contact_count"},
    {"station_reservation_expired_contact_count", :count,
     "station_reservation_expired_contact_count"},
    {"station_reservation_declared_expiration_contact_count", :count,
     "station_reservation_declared_expiration_contact_count"},
    {"station_reservation_missing_expiration_contact_count", :count,
     "station_reservation_missing_expiration_contact_count"},
    {"earliest_station_reservation_expires_at_s", :numeric_min,
     "earliest_station_reservation_expires_at_s"},
    {"station_reservation_contact_ids_by_expiration_status", :merge_string_list_maps,
     "station_reservation_contact_ids_by_expiration_status"},
    {"station_reservation_ids_by_expiration_status", :merge_string_list_maps,
     "station_reservation_ids_by_expiration_status"}
  ]

  @projection_reservation_conflict_fields [
    {"reservation_conflict_contact_count",
     {:mfa, __MODULE__, :projected_contact_count, [:reservation_conflict]}, nil},
    {"reservation_conflict_contact_ids", :merge_string_lists, "reservation_conflict_contact_ids"},
    {"reservation_conflict_match_status_counts", :merge_string_key_count_maps,
     "reservation_conflict_match_status_counts"},
    {"reservation_conflict_contact_ids_by_match_status", :merge_string_list_maps,
     "reservation_conflict_contact_ids_by_match_status"},
    {"reservation_conflict_reservation_ids_by_match_status", :merge_string_list_maps,
     "reservation_conflict_reservation_ids_by_match_status"},
    {"reservation_conflict_direction_counts", :merge_string_key_count_maps,
     "reservation_conflict_direction_counts"},
    {"reservation_conflict_contact_ids_by_direction", :merge_string_list_maps,
     "reservation_conflict_contact_ids_by_direction"},
    {"reservation_conflict_contact_ids_by_direction_and_ground_station",
     :merge_nested_string_list_map_fields,
     [
       "reservation_conflict_contact_ids_by_direction_and_ground_station",
       "reservation_conflict_contact_ids_by_direction_and_ground_station_id"
     ]}
  ]

  @projection_provider_reservation_fields [
    {"provider_reservation_candidate_contact_count", :count,
     "provider_reservation_candidate_contact_count"},
    {"provider_reservation_request_contact_count", :count,
     "provider_reservation_request_contact_count"},
    {"provider_reservation_review_contact_count", :count,
     "provider_reservation_review_contact_count"},
    {"provider_reservation_no_request_contact_count", :count,
     "provider_reservation_no_request_contact_count"},
    {"provider_reservation_request_status_counts", :merge_string_key_count_maps,
     "provider_reservation_request_status_counts"},
    {"provider_reservation_request_contact_ids", :merge_string_lists,
     "provider_reservation_request_contact_ids"},
    {"provider_reservation_review_contact_ids", :merge_string_lists,
     "provider_reservation_review_contact_ids"},
    {"provider_reservation_no_request_contact_ids", :merge_string_lists,
     "provider_reservation_no_request_contact_ids"},
    {"provider_reservation_request_contact_ids_by_ground_station", :merge_string_list_maps,
     "provider_reservation_request_contact_ids_by_ground_station"},
    {"provider_reservation_review_contact_ids_by_ground_station", :merge_string_list_maps,
     "provider_reservation_review_contact_ids_by_ground_station"},
    {"provider_reservation_no_request_contact_ids_by_direction", :merge_string_list_maps,
     "provider_reservation_no_request_contact_ids_by_direction"},
    {"provider_reservation_request_contact_ids_by_direction", :merge_string_list_maps,
     "provider_reservation_request_contact_ids_by_direction"},
    {"provider_reservation_review_contact_ids_by_direction", :merge_string_list_maps,
     "provider_reservation_review_contact_ids_by_direction"},
    {"provider_reservation_no_request_contact_ids_by_direction_and_ground_station",
     :merge_nested_string_list_map_fields,
     ["provider_reservation_no_request_contact_ids_by_direction_and_ground_station"]},
    {"provider_reservation_request_contact_ids_by_direction_and_ground_station",
     :merge_nested_string_list_map_fields,
     ["provider_reservation_request_contact_ids_by_direction_and_ground_station"]},
    {"provider_reservation_review_contact_ids_by_direction_and_ground_station",
     :merge_nested_string_list_map_fields,
     ["provider_reservation_review_contact_ids_by_direction_and_ground_station"]},
    {"provider_reservation_request_contact_ids_by_match_status", :merge_string_list_maps,
     "provider_reservation_request_contact_ids_by_match_status"},
    {"provider_reservation_review_contact_ids_by_match_status", :merge_string_list_maps,
     "provider_reservation_review_contact_ids_by_match_status"},
    {"provider_reservation_request_ids_by_match_status", :merge_string_list_maps,
     "provider_reservation_request_ids_by_match_status"},
    {"provider_reservation_review_ids_by_match_status", :merge_string_list_maps,
     "provider_reservation_review_ids_by_match_status"}
  ]

  @doc "The provenance declaration (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`)."
  def declaration do
    %{
      key: @family,
      name: "contact_allocation",
      replay: %{
        assumptions: ["contact_allocation", "candidate_selection", :import_approval],
        contract: "contact_allocation_report.v1",
        steps: [
          {:fun, &source_counts/2},
          {:copy, Enum.map(@schema_contract_fields, &{&1, :value})},
          {:merge, &allocation_fields/1},
          {:copy, @capacity_pack_fields},
          {:merge, &capacity_pack_contact_count/1},
          {:merge, &station_pressure_fields/1},
          {:merge, &reservation_conflict_fields/1},
          {:copy, @station_reservation_fields},
          {:copy, @provider_reservation_fields}
        ],
        flags: flags()
      },
      projection: %{
        prefix: "source_report_contact_allocation_",
        flags: @pressure_flags,
        groups: projection_groups()
      }
    }
  end

  defp source_counts(summary, _fields) do
    Map.new(
      ~w(source_summary_model_counts source_summary_schema_contract_counts source_artifact_type_counts),
      &{&1, summary |> Map.get(&1, %{}) |> non_empty_map()}
    )
  end

  defp capacity_pack_contact_count(summary) do
    case contact_count(:capacity_pack, summary) do
      0 -> %{"capacity_pack_contact_count" => nil}
      count -> %{"capacity_pack_contact_count" => count}
    end
  end

  # Each flag is true when any of its conditions holds (see Orbital.Lineage.Flags).
  defp flags do
    lists = fn names -> Enum.map(names, &{:nonempty_list, &1}) end
    positives = fn names -> Enum.map(names, &{:positive, &1}) end
    maps = fn names -> Enum.map(names, &{:nonempty_map, &1}) end

    [
      {"branch_local_capacity_pack_pressure",
       [
         {:positive_sum,
          ~w(capacity_pack_required_capacity_fraction capacity_pack_selected_required_capacity_fraction capacity_pack_deferred_required_capacity_fraction)},
         {:any_nonempty_map, @capacity_pack_pressure_maps}
       ] ++
         positives.(~w(reduced_capacity_pack_group_count)) ++
         lists.(
           ~w(capacity_pack_group_ids reduced_capacity_packed_contact_ids reduced_capacity_deferred_contact_ids)
         ) ++
         positives.(
           ~w(allocated_contact_count returned_allocated_contact_count policy_blocked_allocated_contact_count)
         )},
      {"branch_local_provider_reservation_request_pressure",
       positives.(
         ~w(provider_reservation_request_contact_count provider_reservation_review_contact_count)
       ) ++
         lists.(
           ~w(provider_reservation_request_contact_ids provider_reservation_review_contact_ids)
         ) ++ [{:any_nonempty_map, @provider_reservation_maps}], :true_or_nil},
      {"branch_local_contact_allocation_pressure",
       [{:positive_sum, ~w(blocked_row_count deferred_row_count station_pressure_contact_count)}] ++
         maps.(
           ~w(allocation_status_counts allocation_reason_counts effective_allocation_status_counts capacity_pack_status_counts)
         ) ++
         positives.(~w(capacity_pack_contact_count)) ++
         [{:flag, "branch_local_capacity_pack_pressure"}] ++
         lists.(~w(allocated_contact_ids returned_allocated_contact_ids)) ++
         positives.(~w(deferred_contact_count)) ++
         lists.(~w(deferred_contact_ids)) ++
         positives.(~w(blocked_contact_count)) ++
         lists.(~w(blocked_contact_ids)) ++
         maps.(~w(direction_counts contact_ids_by_direction direction_routing)) ++
         lists.(~w(policy_blocked_contact_ids)) ++
         positives.(~w(invalid_contact_input_count duplicate_contact_id_count)) ++
         lists.(~w(invalid_contact_input_ids)) ++
         positives.(~w(status_blocked_contact_count)) ++
         lists.(~w(status_blocked_contact_ids)) ++
         positives.(~w(resource_blocked_contact_count)) ++
         lists.(~w(resource_blocked_contact_ids review_contact_ids)) ++
         [
           {:flag, "branch_local_provider_reservation_request_pressure"},
           {:any_nonempty_map,
            ~w(allocated_contact_ids_by_ground_station returned_allocated_contact_ids_by_ground_station deferred_contact_ids_by_ground_station blocked_contact_ids_by_ground_station policy_blocked_contact_ids_by_ground_station resource_blocking_dimension_counts resource_blocked_contact_ids_by_blocking_dimension resource_blocked_contact_ids_by_spacecraft contact_ids_by_allocation_reason)}
         ]},
      {"branch_local_blocked_allocation_pressure", [{:positive, "blocked_row_count"}]},
      {"branch_local_deferred_allocation_pressure",
       positives.(~w(deferred_row_count deferred_contact_count)) ++
         lists.(~w(deferred_contact_ids)) ++
         [
           {:nonempty_map, "deferred_contact_ids_by_ground_station"},
           {:positive, "capacity_pack_deferred_required_capacity_fraction"},
           {:any_nonempty_map,
            ~w(capacity_pack_deferred_required_capacity_fraction_by_ground_station capacity_pack_deferred_required_capacity_fraction_by_direction capacity_pack_deferred_contact_ids_by_direction capacity_pack_deferred_contact_ids_by_ground_station)}
         ] ++ lists.(~w(reduced_capacity_deferred_contact_ids))},
      {"branch_local_station_pressure",
       positives.(~w(station_pressure_contact_count)) ++
         lists.(~w(station_pressure_contact_ids)) ++
         positives.(~w(station_pressure_review_contact_count)) ++
         lists.(~w(station_pressure_review_contact_ids)) ++
         [{:any_nonempty_map, @station_pressure_maps ++ @station_pressure_direction_maps}]},
      {"branch_local_reservation_conflict_pressure",
       positives.(~w(reservation_conflict_contact_count)) ++
         lists.(~w(reservation_conflict_contact_ids)) ++
         [{:any_nonempty_map, tl(@reservation_conflict_fields)}], :true_or_nil},
      {"branch_local_station_reservation_pressure",
       lists.(~w(station_reservation_ids station_reservation_expires_at_s)) ++
         [{:present, "station_reservation_expiration_now_s"}] ++
         positives.(
           ~w(station_reservation_active_contact_count station_reservation_expired_contact_count station_reservation_declared_expiration_contact_count station_reservation_missing_expiration_contact_count)
         ) ++
         [
           {:present, "earliest_station_reservation_expires_at_s"},
           {:any_nonempty_map, @station_reservation_pressure_maps}
         ], :true_or_nil}
    ]
  end

  # Each group is correlated before its fields are prefixed.
  defp projection_groups do
    [
      %{steps: [{:project, @projection_identity_fields}]},
      %{steps: [{:project, @projection_capacity_pack_fields}]},
      %{
        steps: [{:fun, &projected_allocation_fields/2}],
        select: @projection_allocation_output_fields
      },
      %{
        steps: [
          {:project, @projection_station_pressure_review_fields},
          {:acc, &StationPressureReviewCorrelation.fields/1}
        ],
        select: Enum.map(@projection_station_pressure_review_fields, &elem(&1, 0))
      },
      %{
        steps: [
          {:project, @projection_station_pressure_routing_fields},
          {:acc, &StationPressureRoutingCorrelation.fields/1}
        ],
        select: Enum.map(@projection_station_pressure_routing_fields, &elem(&1, 0))
      },
      %{steps: [{:project, @projection_station_reservation_fields}]},
      %{
        steps: [
          {:project, @projection_reservation_conflict_fields},
          {:acc, &ReservationConflictCorrelation.fields/1}
        ],
        select: Enum.map(@projection_reservation_conflict_fields, &elem(&1, 0))
      },
      %{steps: [{:project, @projection_provider_reservation_fields}]}
    ]
  end

  @doc false
  # The `:contact_count` projection: the distinct contacts of the family summaries.
  def projected_contact_count(kind, summaries) do
    case summaries do
      [] -> nil
      summaries -> summaries |> Enum.map(&contact_count(kind, &1)) |> Enum.sum() |> report_count()
    end
  end

  defp report_count(value) do
    case Orbital.Artifact.Encoding.numeric_or_nil(value) do
      value when is_number(value) and value > 0 -> ceil(value)
      _value -> 0
    end
  end

  defp project_value(operation, source_reports, field),
    do: Project.value(operation, source_reports, @family, field)

  def projected_allocation_fields(family_summary, _fields) do
    source_reports = if family_summary, do: %{@family => family_summary}, else: %{}
    row_count = project_value(:identity_count, source_reports, "row_count")

    outcome =
      OutcomeIdentityCorrelation.field_specs()
      |> Enum.reduce(%{}, fn {count_field, ids_field, routes_field}, fields ->
        fields
        |> Map.put(count_field, project_value(:count, source_reports, count_field))
        |> Map.put(ids_field, project_value(:merge_string_lists, source_reports, ids_field))
        |> Map.put(
          routes_field,
          project_value(:merge_string_list_maps, source_reports, routes_field)
        )
      end)
      |> OutcomeIdentityCorrelation.fields()

    resource =
      @projection_resource_blocking_fields
      |> Map.new(fn {field, operation} ->
        {field, project_value(operation, source_reports, field)}
      end)
      |> ResourceBlockingCorrelation.fields()

    blocked_input =
      BlockedInputIdentityCorrelation.field_pairs()
      |> Enum.reduce(%{}, fn {count_field, ids_field}, fields ->
        fields
        |> Map.put(count_field, project_value(:count, source_reports, count_field))
        |> Map.put(ids_field, project_value(:merge_string_lists, source_reports, ids_field))
      end)
      |> Map.merge(resource)
      |> BlockedInputIdentityCorrelation.fields()

    review =
      ReviewIdentityCorrelation.fields(%{
        "review_contact_ids" =>
          project_value(:merge_string_lists, source_reports, "review_contact_ids")
      })

    reason =
      ReasonIdentityCorrelation.fields(%{
        "allocation_reason_counts" =>
          :merge_string_key_count_maps
          |> project_value(source_reports, "allocation_reason_counts")
          |> CountMapCorrelation.correlated_counts(row_count),
        "contact_ids_by_allocation_reason" =>
          project_value(
            :merge_string_list_maps,
            source_reports,
            "contact_ids_by_allocation_reason"
          )
      })

    row_counts =
      RowCountCorrelation.correlated_counts_or_nil(
        row_count,
        project_value(:count, source_reports, "blocked_row_count"),
        project_value(:count, source_reports, "deferred_row_count")
      ) || %{}

    direction = DirectionRouting.direction_fields_from_summary(family_summary)

    status_counts =
      Map.new(~w(allocation_status_counts effective_allocation_status_counts), fn field ->
        {field,
         :merge_string_key_count_maps
         |> project_value(source_reports, field)
         |> CountMapCorrelation.correlated_counts(row_count)}
      end)

    duplicate_count = project_value(:count, source_reports, "duplicate_contact_id_count")

    row_counts
    |> Map.merge(outcome)
    |> Map.merge(blocked_input)
    |> Map.merge(review)
    |> Map.merge(reason)
    |> Map.merge(direction)
    |> Map.merge(status_counts)
    |> Map.put("duplicate_contact_id_count", duplicate_count)
  end

  @doc """
  The distinct contacts a family summary records for `kind`, from its contact id
  lists and maps, or its count field when it has none.
  """
  def contact_count(:capacity_pack, summary) do
    case @capacity_pack_contact_id_maps
         |> Enum.map(&Map.get(summary, &1))
         |> Enum.filter(&is_map/1) do
      [] -> numeric_report_count(summary, "capacity_pack_contact_count")
      maps -> maps |> Enum.flat_map(&id_map_values/1) |> unique_count()
    end
  end

  def contact_count(:station_pressure, summary),
    do:
      present_contact_count(
        summary,
        @station_pressure_contact_ids,
        "station_pressure_contact_count"
      )

  def contact_count(:station_pressure_review, summary) do
    if Map.has_key?(summary, "station_pressure_review_contact_ids") do
      summary |> Map.get("station_pressure_review_contact_ids") |> list_value() |> unique_count()
    else
      numeric_report_count(summary, "station_pressure_review_contact_count")
    end
  end

  def contact_count(:reservation_conflict, summary) do
    present_contact_count(
      summary,
      @reservation_conflict_contact_ids,
      "reservation_conflict_contact_count"
    )
  end

  # Allocation outcomes

  defp allocation_fields(summary) do
    row_count = summary_integer(summary, "row_count")

    row_counts =
      RowCountCorrelation.correlated_counts(
        row_count,
        summary_integer(summary, "blocked_row_count"),
        summary_integer(summary, "deferred_row_count")
      )

    outcome =
      OutcomeIdentityCorrelation.field_specs()
      |> Enum.reduce(%{}, fn {count_field, ids_field, routes_field}, fields ->
        fields
        |> Map.put(count_field, non_zero_summary_integer(summary, count_field))
        |> Map.put(ids_field, Map.get(summary, ids_field))
        |> Map.put(routes_field, Map.get(summary, routes_field))
      end)
      |> OutcomeIdentityCorrelation.fields()

    review = ReviewIdentityCorrelation.fields(summary)

    resource =
      summary
      |> ResourceBlockingCorrelation.fields()
      |> Map.take(ResourceBlockingCorrelation.fields())

    blocked_input =
      BlockedInputIdentityCorrelation.field_pairs()
      |> Enum.reduce(%{}, fn {count_field, ids_field}, fields ->
        fields
        |> Map.put(count_field, non_zero_summary_integer(summary, count_field))
        |> Map.put(ids_field, Map.get(summary, ids_field))
      end)
      |> Map.merge(resource)
      |> BlockedInputIdentityCorrelation.fields()

    reason =
      ReasonIdentityCorrelation.fields(%{
        "allocation_reason_counts" =>
          summary
          |> Map.get("allocation_reason_counts")
          |> CountMapCorrelation.correlated_counts_or_empty(row_count),
        "contact_ids_by_allocation_reason" => Map.get(summary, "contact_ids_by_allocation_reason")
      })

    direction = DirectionRouting.direction_fields_from_summary(summary)

    status_counts =
      Map.new(
        ~w(allocation_status_counts effective_allocation_status_counts),
        &{&1, summary |> Map.get(&1) |> CountMapCorrelation.correlated_counts_or_empty(row_count)}
      )

    row_counts
    |> Map.merge(outcome)
    |> Map.merge(resource)
    |> Map.merge(blocked_input)
    |> Map.put("review_contact_ids", Map.get(review, "review_contact_ids"))
    |> Map.merge(reason)
    |> Map.merge(direction)
    |> Map.update!("direction_routing", &(&1 || %{}))
    |> Map.merge(status_counts)
    |> Map.put(
      "duplicate_contact_id_count",
      non_zero_summary_integer(summary, "duplicate_contact_id_count")
    )
  end

  # Station pressure and reservation conflicts

  defp station_pressure_fields(summary) do
    review = StationPressureReviewCorrelation.fields(summary)
    routing = StationPressureRoutingCorrelation.fields(summary)

    %{
      "station_pressure_contact_count" => Map.get(routing, "station_pressure_contact_count"),
      "station_pressure_contact_ids" => Map.get(routing, "station_pressure_contact_ids"),
      "station_pressure_review_contact_count" =>
        Map.get(review, "station_pressure_review_contact_count"),
      "station_pressure_review_contact_ids" =>
        Map.get(review, "station_pressure_review_contact_ids")
    }
    |> Map.merge(Map.new(@station_pressure_maps, &{&1, Map.get(routing, &1, %{})}))
    |> Map.merge(Map.new(@station_pressure_direction_maps, &{&1, Map.get(routing, &1)}))
  end

  defp reservation_conflict_fields(summary) do
    nested_field = "reservation_conflict_contact_ids_by_direction_and_ground_station"

    nested_routes =
      [nested_field, nested_field <> "_id"]
      |> Enum.map(&Map.get(summary, &1))
      |> merge_nested_string_list_maps()

    conflict =
      summary
      |> Map.put(nested_field, nested_routes)
      |> ReservationConflictCorrelation.fields()

    @reservation_conflict_fields
    |> Map.new(&{&1, Map.get(conflict, &1)})
    |> Map.put(
      "reservation_conflict_contact_count",
      case Map.get(conflict, "reservation_conflict_contact_count") do
        count when is_number(count) and count <= 0 -> nil
        count -> count
      end
    )
  end

  # Summary values

  defp summary_integer(%{} = summary, field) do
    case Map.get(summary, field) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {integer, ""} -> integer
          _parse -> 0
        end

      _value ->
        0
    end
  end

  defp summary_integer(_summary, _field), do: 0

  defp non_zero_summary_integer(summary, field) do
    case summary_integer(summary, field) do
      0 -> nil
      count -> count
    end
  end

  defp present_contact_count(summary, {list_fields, flat_fields, nested_fields}, count_field) do
    lists = present_values(summary, list_fields)
    flat_maps = present_values(summary, flat_fields)
    nested_maps = present_values(summary, nested_fields)

    if lists != [] or flat_maps != [] or nested_maps != [] do
      Enum.flat_map(lists, &list_value/1)
      |> Kernel.++(Enum.flat_map(flat_maps, &id_map_values/1))
      |> Kernel.++(Enum.flat_map(nested_maps, &nested_id_map_values/1))
      |> unique_count()
    else
      numeric_report_count(summary, count_field)
    end
  end

  defp present_values(summary, fields),
    do: fields |> Enum.filter(&Map.has_key?(summary, &1)) |> Enum.map(&Map.get(summary, &1))

  defp id_map_values(%{} = ids_by_key),
    do: Enum.flat_map(ids_by_key, fn {_key, ids} -> list_value(ids) end)

  defp id_map_values(_ids_by_key), do: []

  defp nested_id_map_values(%{} = ids_by_outer_key) do
    Enum.flat_map(ids_by_outer_key, fn
      {_outer_key, %{} = ids_by_key} -> id_map_values(ids_by_key)
      {_outer_key, _ids_by_key} -> []
    end)
  end

  defp nested_id_map_values(_ids_by_outer_key), do: []

  defp unique_count(ids) do
    ids
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> length()
  end

  defp numeric_report_count(summary, field),
    do: ValueEncoding.numeric_value(Map.get(summary, field)) || 0

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
