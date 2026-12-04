defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactAllocation.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactAllocation.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactAllocation.{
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

  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [merge_nested_string_list_maps: 1, merge_string_list_maps: 1]

  @family "contact_allocation_report"
  @prefix "source_report_contact_allocation_"

  @pressure_fields ~w(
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
  @identity_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"source_summary_model_counts", :merge_string_key_count_maps, "source_summary_model_counts"},
    {"source_summary_schema_contract_counts", :merge_string_key_count_maps,
     "source_summary_schema_contract_counts"},
    {"source_artifact_type_counts", :merge_string_key_count_maps, "source_artifact_type_counts"}
  ]

  @capacity_pack_fields [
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
    {"capacity_pack_contact_count", :contact_count, :capacity_pack},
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

  @resource_blocking_fields [
    {"resource_blocking_dimension_counts", :merge_string_key_count_maps},
    {"resource_blocked_contact_ids_by_blocking_dimension", :merge_string_list_maps},
    {"resource_blocked_contact_ids_by_spacecraft", :merge_string_list_maps},
    {"resource_blocked_contact_ids", :merge_string_lists}
  ]

  @allocation_output_fields ~w(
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

  @station_pressure_review_fields [
    {"station_pressure_review_contact_count", :contact_count, :station_pressure_review},
    {"station_pressure_review_contact_ids", :merge_string_lists,
     "station_pressure_review_contact_ids"}
  ]

  @station_pressure_routing_fields [
    {"station_pressure_contact_count", :contact_count, :station_pressure},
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

  @station_reservation_fields [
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

  @reservation_conflict_fields [
    {"reservation_conflict_contact_count", :contact_count, :reservation_conflict},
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

  @provider_reservation_fields [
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

  # Unlike most source report fields, nil values are kept.
  def source_report_summary_fields(source_reports) do
    identity = project(source_reports, @identity_fields)
    capacity_pack = project(source_reports, @capacity_pack_fields)
    allocation = allocation_fields(source_reports)
    station_pressure = station_pressure_fields(source_reports)
    station_reservation = project(source_reports, @station_reservation_fields)
    reservation_conflict = reservation_conflict_fields(source_reports)
    provider_reservation = project(source_reports, @provider_reservation_fields)

    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.contact_allocation_report",
        "contact_allocation_source_report_provenance_only"
      )

    identity
    |> Map.merge(capacity_pack)
    |> Map.merge(allocation)
    |> Map.merge(station_pressure)
    |> Map.merge(station_reservation)
    |> Map.merge(reservation_conflict)
    |> Map.merge(provider_reservation)
    |> Map.merge(Map.new(@pressure_fields, &{@prefix <> &1, Map.get(summary, &1)}))
  end

  defp allocation_fields(source_reports) do
    row_count = value(:identity_count, source_reports, "row_count")

    outcome =
      OutcomeIdentityCorrelation.field_specs()
      |> Enum.reduce(%{}, fn {count_field, ids_field, routes_field}, fields ->
        fields
        |> Map.put(count_field, value(:count, source_reports, count_field))
        |> Map.put(ids_field, value(:merge_string_lists, source_reports, ids_field))
        |> Map.put(routes_field, value(:merge_string_list_maps, source_reports, routes_field))
      end)
      |> OutcomeIdentityCorrelation.fields()

    resource =
      @resource_blocking_fields
      |> Map.new(fn {field, operation} -> {field, value(operation, source_reports, field)} end)
      |> ResourceBlockingCorrelation.fields()

    blocked_input =
      BlockedInputIdentityCorrelation.field_pairs()
      |> Enum.reduce(%{}, fn {count_field, ids_field}, fields ->
        fields
        |> Map.put(count_field, value(:count, source_reports, count_field))
        |> Map.put(ids_field, value(:merge_string_lists, source_reports, ids_field))
      end)
      |> Map.merge(resource)
      |> BlockedInputIdentityCorrelation.fields()

    review =
      ReviewIdentityCorrelation.fields(%{
        "review_contact_ids" => value(:merge_string_lists, source_reports, "review_contact_ids")
      })

    reason =
      ReasonIdentityCorrelation.fields(%{
        "allocation_reason_counts" =>
          :merge_string_key_count_maps
          |> value(source_reports, "allocation_reason_counts")
          |> CountMapCorrelation.correlated_counts(row_count),
        "contact_ids_by_allocation_reason" =>
          value(:merge_string_list_maps, source_reports, "contact_ids_by_allocation_reason")
      })

    row_counts =
      RowCountCorrelation.correlated_counts_or_nil(
        row_count,
        value(:count, source_reports, "blocked_row_count"),
        value(:count, source_reports, "deferred_row_count")
      ) || %{}

    direction =
      source_reports
      |> Map.get(@family)
      |> DirectionRouting.direction_fields_from_summary()

    status_counts =
      Map.new(~w(allocation_status_counts effective_allocation_status_counts), fn field ->
        {field,
         :merge_string_key_count_maps
         |> value(source_reports, field)
         |> CountMapCorrelation.correlated_counts(row_count)}
      end)

    duplicate_count = value(:count, source_reports, "duplicate_contact_id_count")

    row_counts
    |> Map.merge(outcome)
    |> Map.merge(blocked_input)
    |> Map.merge(review)
    |> Map.merge(reason)
    |> Map.merge(direction)
    |> Map.merge(status_counts)
    |> Map.put("duplicate_contact_id_count", duplicate_count)
    |> prefixed(@allocation_output_fields)
  end

  defp station_pressure_fields(source_reports) do
    review =
      source_reports
      |> fields(@station_pressure_review_fields)
      |> StationPressureReviewCorrelation.fields()

    routing =
      source_reports
      |> fields(@station_pressure_routing_fields)
      |> StationPressureRoutingCorrelation.fields()

    routing
    |> prefixed(Enum.map(@station_pressure_routing_fields, &elem(&1, 0)))
    |> Map.merge(prefixed(review, Enum.map(@station_pressure_review_fields, &elem(&1, 0))))
  end

  defp reservation_conflict_fields(source_reports) do
    source_reports
    |> fields(@reservation_conflict_fields)
    |> ReservationConflictCorrelation.fields()
    |> prefixed(Enum.map(@reservation_conflict_fields, &elem(&1, 0)))
  end

  defp project(source_reports, specs) do
    Map.new(specs, fn {suffix, operation, field} ->
      {@prefix <> suffix, value(operation, source_reports, field)}
    end)
  end

  defp fields(source_reports, specs) do
    Map.new(specs, fn {field, operation, source_field} ->
      {field, value(operation, source_reports, source_field)}
    end)
  end

  defp prefixed(fields, keys), do: Map.new(keys, &{@prefix <> &1, Map.get(fields, &1)})

  defp value(:merge_string_key_count_maps, source_reports, field) do
    source_reports
    |> field_values(field)
    |> Enum.reject(&(&1 in [nil, %{}]))
    |> Enum.reduce(%{}, fn count_map, acc ->
      Enum.reduce(count_map, acc, fn {key, value}, acc ->
        Map.update(acc, to_string(key), value, fn
          current when is_integer(current) and is_integer(value) -> current + value
          current -> current
        end)
      end)
    end)
    |> non_empty_map()
  end

  defp value(:merge_numeric_lists, source_reports, field) do
    source_reports
    |> summaries()
    |> Enum.flat_map(&(Map.get(&1, field) |> List.wrap()))
    |> List.flatten()
    |> Enum.map(&ValueEncoding.numeric_value/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      numbers -> numbers
    end
  end

  defp value(:merge_string_list_map_fields, source_reports, fields),
    do: source_reports |> field_values(fields) |> merge_string_list_maps()

  defp value(:merge_nested_string_list_map_fields, source_reports, fields),
    do: source_reports |> field_values(fields) |> merge_nested_string_list_maps()

  defp value(:contact_count, source_reports, kind) do
    case summaries(source_reports) do
      [] ->
        nil

      summaries ->
        summaries
        |> Enum.map(&Summary.contact_count(kind, &1))
        |> Enum.sum()
        |> report_count()
    end
  end

  defp value(operation, source_reports, field),
    do: SourceReportProjection.value(operation, source_reports, @family, field)

  defp summaries(source_reports), do: source_reports |> Map.take([@family]) |> Map.values()

  defp field_values(source_reports, fields) when is_list(fields) do
    source_reports
    |> summaries()
    |> Enum.flat_map(fn summary -> Enum.map(fields, &Map.get(summary, &1)) end)
  end

  defp field_values(source_reports, field),
    do: source_reports |> summaries() |> Enum.map(&Map.get(&1, field))

  defp report_count(value) do
    case ValueEncoding.numeric_value(value) do
      value when is_number(value) and value > 0 -> ceil(value)
      _value -> 0
    end
  end

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
