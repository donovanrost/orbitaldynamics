defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactAllocation.Summary do
  @moduledoc false
  # Replays a candidate refresh's contact allocation source report summary: the
  # allocation outcomes, capacity pack, station pressure, reservation conflict,
  # station reservation and provider reservation request fields it records, with
  # their counts, contact ids and routes correlated, and the branch-local pressure
  # they imply.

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
    {"capacity_pack_contact_count", :capacity_pack_contact_count},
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

  def summary(allocation_summary, summary_source, replay_scope) do
    allocation = allocation_fields(allocation_summary)
    capacity_pack = copy_fields(allocation_summary, @capacity_pack_fields)
    station_pressure = station_pressure_fields(allocation_summary)
    reservation_conflict = reservation_conflict_fields(allocation_summary)
    station_reservation = copy_fields(allocation_summary, @station_reservation_fields)
    provider_reservation = copy_fields(allocation_summary, @provider_reservation_fields)

    source_counts =
      Map.new(
        ~w(source_summary_model_counts source_summary_schema_contract_counts source_artifact_type_counts),
        &{&1, allocation_summary |> Map.get(&1, %{}) |> non_empty_map()}
      )

    schema_contracts = Map.new(@schema_contract_fields, &{&1, Map.get(allocation_summary, &1)})
    source_report_paths = Map.get(allocation_summary, "paths") || []

    capacity_pack_pressure =
      capacity_pack_pressure?(
        capacity_pack,
        allocation["allocated_contact_count"],
        allocation["returned_allocated_contact_count"],
        allocation["policy_blocked_allocated_contact_count"]
      )

    pressure =
      pressure_fields(
        allocation,
        capacity_pack,
        station_pressure,
        reservation_conflict,
        station_reservation,
        provider_reservation,
        capacity_pack_pressure
      )

    %{
      "model" => "artifact_only_candidate_refresh_contact_allocation_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(allocation_summary, "contact_allocation_report.v1"),
      "source_report_count" => summary_integer(allocation_summary, "count"),
      "source_report_row_count" => summary_integer(allocation_summary, "row_count"),
      "source_report_paths" => source_report_paths,
      "trust_boundary_status" => Map.get(allocation_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(allocation_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_contact_allocation_replay_summary",
        "contact_allocation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_contact_allocation_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(source_counts)
    |> Map.merge(schema_contracts)
    |> Map.merge(allocation)
    |> Map.merge(capacity_pack)
    |> Map.merge(station_pressure)
    |> Map.merge(reservation_conflict)
    |> Map.merge(station_reservation)
    |> Map.merge(provider_reservation)
    |> Map.merge(pressure)
    |> ValueEncoding.compact_nil_values()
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

  # Branch-local pressure. Each check keeps its original order: a check that reads a
  # malformed value raises only if the checks before it were all false.

  defp pressure_fields(
         allocation,
         capacity_pack,
         station_pressure,
         reservation_conflict,
         station_reservation,
         provider_reservation,
         capacity_pack_pressure
       ) do
    provider_reservation_pressure = provider_reservation_pressure?(provider_reservation)

    %{
      "branch_local_contact_allocation_pressure" =>
        contact_allocation_pressure?(
          allocation,
          station_pressure,
          capacity_pack,
          capacity_pack_pressure,
          provider_reservation_pressure
        ),
      "branch_local_blocked_allocation_pressure" => allocation["blocked_row_count"] > 0,
      "branch_local_deferred_allocation_pressure" =>
        deferred_allocation_pressure?(allocation, capacity_pack),
      "branch_local_station_pressure" => station_pressure_pressure?(station_pressure),
      "branch_local_capacity_pack_pressure" => capacity_pack_pressure,
      "branch_local_reservation_conflict_pressure" =>
        if(reservation_conflict_pressure?(reservation_conflict), do: true),
      "branch_local_station_reservation_pressure" =>
        if(station_reservation_pressure?(station_reservation), do: true),
      "branch_local_provider_reservation_request_pressure" =>
        if(provider_reservation_pressure, do: true)
    }
  end

  defp contact_allocation_pressure?(
         allocation,
         station_pressure,
         capacity_pack,
         capacity_pack_pressure,
         provider_reservation_pressure
       ) do
    allocation["blocked_row_count"] + allocation["deferred_row_count"] +
      (station_pressure["station_pressure_contact_count"] || 0) > 0 or
      map_size(allocation["allocation_status_counts"]) > 0 or
      map_size(allocation["allocation_reason_counts"]) > 0 or
      map_size(allocation["effective_allocation_status_counts"]) > 0 or
      map_size(capacity_pack["capacity_pack_status_counts"] || %{}) > 0 or
      (capacity_pack["capacity_pack_contact_count"] || 0) > 0 or
      capacity_pack_pressure or
      (allocation["allocated_contact_ids"] || []) != [] or
      (allocation["returned_allocated_contact_ids"] || []) != [] or
      (allocation["deferred_contact_count"] || 0) > 0 or
      (allocation["deferred_contact_ids"] || []) != [] or
      (allocation["blocked_contact_count"] || 0) > 0 or
      (allocation["blocked_contact_ids"] || []) != [] or
      map_size(allocation["direction_counts"] || %{}) > 0 or
      map_size(allocation["contact_ids_by_direction"] || %{}) > 0 or
      map_size(allocation["direction_routing"]) > 0 or
      (allocation["policy_blocked_contact_ids"] || []) != [] or
      (allocation["invalid_contact_input_count"] || 0) > 0 or
      (allocation["duplicate_contact_id_count"] || 0) > 0 or
      (allocation["invalid_contact_input_ids"] || []) != [] or
      (allocation["status_blocked_contact_count"] || 0) > 0 or
      (allocation["status_blocked_contact_ids"] || []) != [] or
      (allocation["resource_blocked_contact_count"] || 0) > 0 or
      (allocation["resource_blocked_contact_ids"] || []) != [] or
      (allocation["review_contact_ids"] || []) != [] or
      provider_reservation_pressure or
      map_size(allocation["allocated_contact_ids_by_ground_station"] || %{}) > 0 or
      map_size(allocation["returned_allocated_contact_ids_by_ground_station"] || %{}) > 0 or
      map_size(allocation["deferred_contact_ids_by_ground_station"] || %{}) > 0 or
      map_size(allocation["blocked_contact_ids_by_ground_station"] || %{}) > 0 or
      map_size(allocation["policy_blocked_contact_ids_by_ground_station"] || %{}) > 0 or
      map_size(allocation["resource_blocking_dimension_counts"] || %{}) > 0 or
      map_size(allocation["resource_blocked_contact_ids_by_blocking_dimension"] || %{}) > 0 or
      map_size(allocation["resource_blocked_contact_ids_by_spacecraft"] || %{}) > 0 or
      map_size(allocation["contact_ids_by_allocation_reason"] || %{}) > 0
  end

  defp deferred_allocation_pressure?(allocation, capacity_pack) do
    allocation["deferred_row_count"] > 0 or
      (allocation["deferred_contact_count"] || 0) > 0 or
      (allocation["deferred_contact_ids"] || []) != [] or
      map_size(allocation["deferred_contact_ids_by_ground_station"] || %{}) > 0 or
      (capacity_pack["capacity_pack_deferred_required_capacity_fraction"] || 0.0) > 0.0 or
      map_size(
        capacity_pack["capacity_pack_deferred_required_capacity_fraction_by_ground_station"] ||
          %{}
      ) > 0 or
      map_size(
        capacity_pack["capacity_pack_deferred_required_capacity_fraction_by_direction"] || %{}
      ) > 0 or
      map_size(capacity_pack["capacity_pack_deferred_contact_ids_by_direction"] || %{}) > 0 or
      map_size(capacity_pack["capacity_pack_deferred_contact_ids_by_ground_station"] || %{}) > 0 or
      (capacity_pack["reduced_capacity_deferred_contact_ids"] || []) != []
  end

  defp capacity_pack_pressure?(
         capacity_pack,
         allocated_contact_count,
         returned_allocated_contact_count,
         policy_blocked_allocated_contact_count
       ) do
    (capacity_pack["capacity_pack_required_capacity_fraction"] || 0.0) +
      (capacity_pack["capacity_pack_selected_required_capacity_fraction"] || 0.0) +
      (capacity_pack["capacity_pack_deferred_required_capacity_fraction"] || 0.0) > 0.0 or
      maps_present?(capacity_pack, @capacity_pack_pressure_maps) or
      (capacity_pack["reduced_capacity_pack_group_count"] || 0) > 0 or
      (capacity_pack["capacity_pack_group_ids"] || []) != [] or
      (capacity_pack["reduced_capacity_packed_contact_ids"] || []) != [] or
      (capacity_pack["reduced_capacity_deferred_contact_ids"] || []) != [] or
      (allocated_contact_count || 0) > 0 or
      (returned_allocated_contact_count || 0) > 0 or
      (policy_blocked_allocated_contact_count || 0) > 0
  end

  defp station_pressure_pressure?(station_pressure) do
    (station_pressure["station_pressure_contact_count"] || 0) > 0 or
      (station_pressure["station_pressure_contact_ids"] || []) != [] or
      (station_pressure["station_pressure_review_contact_count"] || 0) > 0 or
      (station_pressure["station_pressure_review_contact_ids"] || []) != [] or
      maps_present?(station_pressure, @station_pressure_maps ++ @station_pressure_direction_maps)
  end

  defp reservation_conflict_pressure?(reservation_conflict) do
    (reservation_conflict["reservation_conflict_contact_count"] || 0) > 0 or
      (reservation_conflict["reservation_conflict_contact_ids"] || []) != [] or
      maps_present?(reservation_conflict, tl(@reservation_conflict_fields))
  end

  defp station_reservation_pressure?(station_reservation) do
    (station_reservation["station_reservation_ids"] || []) != [] or
      (station_reservation["station_reservation_expires_at_s"] || []) != [] or
      not is_nil(station_reservation["station_reservation_expiration_now_s"]) or
      (station_reservation["station_reservation_active_contact_count"] || 0) > 0 or
      (station_reservation["station_reservation_expired_contact_count"] || 0) > 0 or
      (station_reservation["station_reservation_declared_expiration_contact_count"] || 0) > 0 or
      (station_reservation["station_reservation_missing_expiration_contact_count"] || 0) > 0 or
      not is_nil(station_reservation["earliest_station_reservation_expires_at_s"]) or
      maps_present?(station_reservation, @station_reservation_pressure_maps)
  end

  defp provider_reservation_pressure?(provider_reservation) do
    (provider_reservation["provider_reservation_request_contact_count"] || 0) > 0 or
      (provider_reservation["provider_reservation_review_contact_count"] || 0) > 0 or
      (provider_reservation["provider_reservation_request_contact_ids"] || []) != [] or
      (provider_reservation["provider_reservation_review_contact_ids"] || []) != [] or
      maps_present?(provider_reservation, @provider_reservation_maps)
  end

  defp maps_present?(fields, keys), do: Enum.any?(keys, &(map_size(fields[&1] || %{}) > 0))

  # Summary values

  defp copy_fields(summary, specs),
    do: Map.new(specs, fn {field, how} -> {field, copy(how, summary, field)} end)

  defp copy(:map, summary, field), do: Map.get(summary, field, %{})
  defp copy(:value, summary, field), do: Map.get(summary, field)
  defp copy(:number, summary, field), do: ValueEncoding.numeric_value(Map.get(summary, field))
  defp copy(:fraction, summary, field), do: copy(:number, summary, field) || 0.0
  defp copy(:count, summary, field), do: non_zero_summary_integer(summary, field)

  defp copy(:capacity_pack_contact_count, summary, _field) do
    case contact_count(:capacity_pack, summary) do
      0 -> nil
      count -> count
    end
  end

  defp source_report_summary_contract(summary, default_contract) when map_size(summary) > 0 do
    case Map.get(summary, "contract", default_contract) do
      contract when is_binary(contract) and contract != "" -> contract
      _contract -> nil
    end
  end

  defp source_report_summary_contract(_summary, _default_contract), do: nil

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
