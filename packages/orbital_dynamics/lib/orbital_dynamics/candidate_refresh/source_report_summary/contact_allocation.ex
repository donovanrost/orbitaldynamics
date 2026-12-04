defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactAllocation do
  @moduledoc false
  # Summarizes the `contact_allocation_report.v1` inputs of a candidate refresh, and
  # turns contact allocation summary artifacts back into reports that can be
  # summarized the same way.
  #
  # Report values are read by `Report` (allocation rows) and one reader per sub-report
  # (capacity pack, station pressure, reservation conflict, station reservation and
  # provider reservation request), merged across reports per field, then correlated
  # so that counts, contact ids and routes agree.

  alias __MODULE__.{
    BlockedInputIdentityCorrelation,
    CapacityPackReport,
    CountMapCorrelation,
    DirectionRouting,
    OutcomeIdentityCorrelation,
    ProviderReservationReport,
    ReasonIdentityCorrelation,
    Report,
    ReservationConflictCorrelation,
    ReservationConflictReport,
    ResourceBlockingCorrelation,
    ReviewIdentityCorrelation,
    RowCountCorrelation,
    StationPressureReport,
    StationPressureReviewCorrelation,
    StationPressureRoutingCorrelation,
    StationReservationReport
  }

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding
  alias OrbitalDynamics.Communications.ContactAllocation, as: CommunicationsContactAllocation

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      merge_count_maps: 1,
      merge_nested_string_list_maps: 1,
      merge_numeric_maps: 1,
      merge_string_list_maps: 1,
      merge_string_lists: 1,
      normalize_trust_boundaries: 1,
      numeric_report_count: 2,
      sorted_string_values: 1,
      source_report_trust_boundaries: 1,
      sum_report_count: 2,
      sum_report_numeric_values: 2
    ]

  # Summary fields are declared as {field, merge across reports, report reader} and
  # computed group by group in this order, so malformed input raises the same error
  # as it always has. Each group drops nil fields.

  @station_reservation_fields [
    {"station_reservation_match_status_counts", :counts,
     &StationReservationReport.match_status_counts/1},
    {"station_reservation_status_counts", :counts, &StationReservationReport.status_counts/1},
    {"station_reserved_by_counts", :counts, &StationReservationReport.reserved_by_counts/1},
    {"station_reservation_ids", :strings, &StationReservationReport.ids/1},
    {"station_reservation_contact_ids_by_match_status", :ids,
     &StationReservationReport.contact_ids_by_match_status/1},
    {"station_reservation_ids_by_match_status", :ids,
     &StationReservationReport.ids_by_match_status/1},
    {"station_reservation_contact_ids_by_status", :ids,
     &StationReservationReport.contact_ids_by_status/1},
    {"station_reservation_contact_ids_by_reserved_by", :ids,
     &StationReservationReport.contact_ids_by_reserved_by/1},
    {"station_reservation_ids_by_status", :ids, &StationReservationReport.ids_by_status/1},
    {"station_reservation_ids_by_reserved_by", :ids,
     &StationReservationReport.ids_by_reserved_by/1},
    {"station_reservation_expires_at_s", :numbers, &StationReservationReport.expires_at_s/1},
    {"station_reservation_expiration_status_counts", :counts,
     &StationReservationReport.expiration_status_counts/1},
    {"station_reservation_contact_ids_by_expiration_status", :ids,
     &StationReservationReport.contact_ids_by_expiration_status/1},
    {"station_reservation_ids_by_expiration_status", :ids,
     &StationReservationReport.ids_by_expiration_status/1},
    {"station_reservation_expiration_now_s", :min, &StationReservationReport.expiration_now_s/1},
    {"earliest_station_reservation_expires_at_s", :min,
     &StationReservationReport.earliest_expires_at_s/1},
    {"station_reservation_active_contact_count", :count,
     &StationReservationReport.active_contact_count/1},
    {"station_reservation_expired_contact_count", :count,
     &StationReservationReport.expired_contact_count/1},
    {"station_reservation_declared_expiration_contact_count", :count,
     &StationReservationReport.declared_expiration_contact_count/1},
    {"station_reservation_missing_expiration_contact_count", :count,
     &StationReservationReport.missing_expiration_contact_count/1}
  ]

  @allocation_fields [
    {"allocation_status_counts", :positive_counts, &Report.status_counts/1},
    {"effective_allocation_status_counts", :positive_counts, &Report.effective_status_counts/1},
    {"allocation_reason_counts", :positive_counts, &Report.reason_counts/1},
    {"direction_counts", :counts, &Report.direction_counts/1},
    {"resource_blocking_dimension_counts", :counts, &Report.resource_blocking_dimension_counts/1},
    {"allocated_contact_ids", :strings, &Report.allocated_contact_ids/1},
    {"returned_allocated_contact_ids", :strings, &Report.returned_allocated_contact_ids/1},
    {"deferred_contact_ids", :strings, &Report.deferred_contact_ids/1},
    {"blocked_contact_ids", :strings, &Report.blocked_contact_ids/1},
    {"policy_blocked_contact_ids", :strings, &Report.policy_blocked_contact_ids/1},
    {"invalid_contact_input_ids", :strings, &Report.invalid_contact_input_ids/1},
    {"status_blocked_contact_ids", :strings, &Report.status_blocked_contact_ids/1},
    {"resource_blocked_contact_ids", :strings, &Report.resource_blocked_contact_ids/1},
    {"review_contact_ids", :strings, &Report.review_contact_ids/1},
    {"contact_ids_by_direction", :ids, &Report.contact_ids_by_direction/1},
    {"allocated_contact_ids_by_ground_station", :ids, &Report.allocated_contact_ids_by_station/1},
    {"returned_allocated_contact_ids_by_ground_station", :ids,
     &Report.returned_allocated_contact_ids_by_station/1},
    {"deferred_contact_ids_by_ground_station", :ids, &Report.deferred_contact_ids_by_station/1},
    {"blocked_contact_ids_by_ground_station", :ids, &Report.blocked_contact_ids_by_station/1},
    {"policy_blocked_contact_ids_by_ground_station", :ids,
     &Report.policy_blocked_contact_ids_by_station/1},
    {"resource_blocked_contact_ids_by_blocking_dimension", :ids,
     &Report.resource_blocked_contact_ids_by_dimension/1},
    {"resource_blocked_contact_ids_by_spacecraft", :ids,
     &Report.resource_blocked_contact_ids_by_spacecraft/1},
    {"contact_ids_by_allocation_reason", :ids, &Report.contact_ids_by_allocation_reason/1},
    {"row_count", :count, &Report.row_count/1},
    {"blocked_row_count", :count, &Report.blocked_row_count/1},
    {"deferred_row_count", :count, &Report.deferred_row_count/1},
    {"allocated_contact_count", :count, &Report.allocated_contact_count/1},
    {"returned_allocated_contact_count", :count, &Report.returned_allocated_contact_count/1},
    {"deferred_contact_count", :count, &Report.deferred_contact_count/1},
    {"blocked_contact_count", :count, &Report.blocked_contact_count/1},
    {"policy_blocked_allocated_contact_count", :count,
     &Report.policy_blocked_allocated_contact_count/1},
    {"invalid_contact_input_count", :count, &Report.invalid_contact_input_count/1},
    {"duplicate_contact_id_count", :count, &Report.duplicate_contact_id_count/1},
    {"status_blocked_contact_count", :count, &Report.status_blocked_contact_count/1},
    {"resource_blocked_contact_count", :count, &Report.resource_blocked_contact_count/1}
  ]

  @capacity_pack_fields [
    {"capacity_pack_contact_count", :count, &CapacityPackReport.contact_count/1},
    {"reduced_capacity_pack_group_count", :count, &CapacityPackReport.reduced_group_count/1},
    {"capacity_pack_status_counts", :counts, &CapacityPackReport.status_counts/1},
    {"capacity_pack_contact_status_counts", :counts, &CapacityPackReport.contact_status_counts/1},
    {"reduced_capacity_pack_status_counts", :counts, &CapacityPackReport.reduced_status_counts/1},
    {"capacity_pack_group_ids", :strings, &CapacityPackReport.group_ids/1},
    {"reduced_capacity_packed_contact_ids", :strings, &CapacityPackReport.packed_contact_ids/1},
    {"reduced_capacity_deferred_contact_ids", :strings,
     &CapacityPackReport.deferred_contact_ids/1},
    {"capacity_pack_contact_ids_by_ground_station", :ids,
     &CapacityPackReport.contact_ids_by_station/1},
    {"capacity_pack_contact_ids_by_direction", :ids,
     &CapacityPackReport.contact_ids_by_direction/1},
    {"capacity_pack_contact_ids_by_status", :ids, &CapacityPackReport.contact_ids_by_status/1},
    {"capacity_pack_group_ids_by_status", :ids, &CapacityPackReport.group_ids_by_status/1},
    {"capacity_pack_selected_contact_ids_by_ground_station", :ids,
     &CapacityPackReport.selected_contact_ids_by_station/1},
    {"capacity_pack_selected_contact_ids_by_direction", :ids,
     &CapacityPackReport.selected_contact_ids_by_direction/1},
    {"capacity_pack_deferred_contact_ids_by_ground_station", :ids,
     &CapacityPackReport.deferred_contact_ids_by_station/1},
    {"capacity_pack_deferred_contact_ids_by_direction", :ids,
     &CapacityPackReport.deferred_contact_ids_by_direction/1},
    {"required_capacity_fraction_source_counts", :counts,
     &CapacityPackReport.required_capacity_source_counts/1},
    {"required_capacity_fraction_contact_ids_by_source", :ids,
     &CapacityPackReport.required_capacity_contact_ids_by_source/1},
    {"capacity_pack_required_capacity_fraction", :fraction,
     &CapacityPackReport.required_fraction/1},
    {"capacity_pack_selected_required_capacity_fraction", :fraction,
     &CapacityPackReport.selected_required_fraction/1},
    {"capacity_pack_deferred_required_capacity_fraction", :fraction,
     &CapacityPackReport.deferred_required_fraction/1},
    {"capacity_pack_required_capacity_fraction_by_status", :fractions,
     &CapacityPackReport.required_fraction_by_status/1},
    {"capacity_pack_required_capacity_fraction_by_ground_station", :fractions,
     &CapacityPackReport.required_fraction_by_station/1},
    {"capacity_pack_required_capacity_fraction_by_direction", :fractions,
     &CapacityPackReport.required_fraction_by_direction/1},
    {"capacity_pack_selected_required_capacity_fraction_by_ground_station", :fractions,
     &CapacityPackReport.selected_required_fraction_by_station/1},
    {"capacity_pack_selected_required_capacity_fraction_by_direction", :fractions,
     &CapacityPackReport.selected_required_fraction_by_direction/1},
    {"capacity_pack_deferred_required_capacity_fraction_by_ground_station", :fractions,
     &CapacityPackReport.deferred_required_fraction_by_station/1},
    {"capacity_pack_deferred_required_capacity_fraction_by_direction", :fractions,
     &CapacityPackReport.deferred_required_fraction_by_direction/1}
  ]

  @station_pressure_fields [
    {"station_pressure_contact_count", :count, &StationPressureReport.contact_count/1},
    {"station_pressure_review_contact_count", :count,
     &StationPressureReport.review_contact_count/1},
    {"station_pressure_ground_station_counts", :counts,
     &StationPressureReport.ground_station_counts/1},
    {"station_pressure_availability_counts", :counts,
     &StationPressureReport.availability_counts/1},
    {"station_pressure_precedence_availability_counts", :counts,
     &StationPressureReport.precedence_availability_counts/1},
    {"station_pressure_precedence_rank_counts", :counts,
     &StationPressureReport.precedence_rank_counts/1},
    {"station_pressure_status_counts", :counts, &StationPressureReport.status_counts/1},
    {"station_pressure_direction_counts", :counts, &StationPressureReport.direction_counts/1},
    {"station_pressure_contact_ids", :strings, &StationPressureReport.contact_ids/1},
    {"station_pressure_review_contact_ids", :strings,
     &StationPressureReport.review_contact_ids/1},
    {"station_pressure_contact_ids_by_ground_station", :ids,
     &StationPressureReport.contact_ids_by_ground_station/1},
    {"station_pressure_contact_ids_by_availability", :ids,
     &StationPressureReport.contact_ids_by_availability/1},
    {"station_pressure_contact_ids_by_precedence_availability", :ids,
     &StationPressureReport.contact_ids_by_precedence_availability/1},
    {"station_pressure_contact_ids_by_precedence_rank", :ids,
     &StationPressureReport.contact_ids_by_precedence_rank/1},
    {"station_pressure_contact_ids_by_status", :ids,
     &StationPressureReport.contact_ids_by_status/1},
    {"station_pressure_contact_ids_by_direction", :ids,
     &StationPressureReport.contact_ids_by_direction/1},
    {"station_pressure_contact_ids_by_direction_and_ground_station", :nested_ids,
     &StationPressureReport.contact_ids_by_direction_and_station/1}
  ]

  @reservation_conflict_fields [
    {"reservation_conflict_contact_count", :count, &ReservationConflictReport.contact_count/1},
    {"reservation_conflict_match_status_counts", :counts,
     &ReservationConflictReport.match_status_counts/1},
    {"reservation_conflict_direction_counts", :counts,
     &ReservationConflictReport.direction_counts/1},
    {"reservation_conflict_contact_ids", :strings, &ReservationConflictReport.contact_ids/1},
    {"reservation_conflict_contact_ids_by_match_status", :ids,
     &ReservationConflictReport.contact_ids_by_match_status/1},
    {"reservation_conflict_reservation_ids_by_match_status", :ids,
     &ReservationConflictReport.reservation_ids_by_match_status/1},
    {"reservation_conflict_contact_ids_by_direction", :ids,
     &ReservationConflictReport.contact_ids_by_direction/1},
    {"reservation_conflict_contact_ids_by_direction_and_ground_station", :nested_ids,
     &ReservationConflictReport.contact_ids_by_direction_and_station/1}
  ]

  @provider_reservation_fields [
    {"provider_reservation_candidate_contact_count", :count,
     &ProviderReservationReport.candidate_contact_count/1},
    {"provider_reservation_request_contact_count", :count,
     &ProviderReservationReport.request_contact_count/1},
    {"provider_reservation_review_contact_count", :count,
     &ProviderReservationReport.review_contact_count/1},
    {"provider_reservation_no_request_contact_count", :count,
     &ProviderReservationReport.no_request_contact_count/1},
    {"provider_reservation_request_status_counts", :counts,
     &ProviderReservationReport.request_status_counts/1},
    {"provider_reservation_request_contact_ids", :strings,
     &ProviderReservationReport.request_contact_ids/1},
    {"provider_reservation_review_contact_ids", :strings,
     &ProviderReservationReport.review_contact_ids/1},
    {"provider_reservation_no_request_contact_ids", :strings,
     &ProviderReservationReport.no_request_contact_ids/1},
    {"provider_reservation_request_contact_ids_by_ground_station", :ids,
     &ProviderReservationReport.request_contact_ids_by_station/1},
    {"provider_reservation_review_contact_ids_by_ground_station", :ids,
     &ProviderReservationReport.review_contact_ids_by_station/1},
    {"provider_reservation_no_request_contact_ids_by_direction", :ids,
     &ProviderReservationReport.no_request_contact_ids_by_direction/1},
    {"provider_reservation_request_contact_ids_by_direction", :ids,
     &ProviderReservationReport.request_contact_ids_by_direction/1},
    {"provider_reservation_review_contact_ids_by_direction", :ids,
     &ProviderReservationReport.review_contact_ids_by_direction/1},
    {"provider_reservation_no_request_contact_ids_by_direction_and_ground_station", :nested_ids,
     &ProviderReservationReport.no_request_contact_ids_by_direction_and_station/1},
    {"provider_reservation_request_contact_ids_by_direction_and_ground_station", :nested_ids,
     &ProviderReservationReport.request_contact_ids_by_direction_and_station/1},
    {"provider_reservation_review_contact_ids_by_direction_and_ground_station", :nested_ids,
     &ProviderReservationReport.review_contact_ids_by_direction_and_station/1},
    {"provider_reservation_request_contact_ids_by_match_status", :ids,
     &ProviderReservationReport.request_contact_ids_by_match_status/1},
    {"provider_reservation_review_contact_ids_by_match_status", :ids,
     &ProviderReservationReport.review_contact_ids_by_match_status/1},
    {"provider_reservation_request_ids_by_match_status", :ids,
     &ProviderReservationReport.request_ids_by_match_status/1},
    {"provider_reservation_review_ids_by_match_status", :ids,
     &ProviderReservationReport.review_ids_by_match_status/1}
  ]

  @source_summary_schema_contracts [
    {"provider_reservation_request_summary_schema_contract",
     "contact_allocation_provider_reservation_request_summary.v1"},
    {"contact_allocation_summary_schema_contract", "contact_allocation_summary.v1"},
    {"station_pressure_summary_schema_contract",
     "contact_allocation_station_pressure_summary.v1"},
    {"reservation_conflict_summary_schema_contract",
     "contact_allocation_reservation_conflict_summary.v1"},
    {"capacity_pack_summary_schema_contract", "contact_allocation_capacity_pack_summary.v1"}
  ]

  # Fields a preserved summary report copies from a summary artifact, as
  # {field, how}: `:value` as-is, `:count` a non-negative count, `:number` numeric,
  # `:strings` a sorted string list, `:ids` a map of sorted string lists.
  @preserved_count_fields [
    {"allocated_contact_count", :count},
    {"returned_allocated_contact_count", :count},
    {"policy_blocked_allocated_contact_count", :count},
    {"deferred_contact_count", :count},
    {"blocked_contact_count", :count},
    {"invalid_contact_input_count", :count},
    {"status_blocked_contact_count", :count},
    {"resource_blocked_contact_count", :count},
    {"duplicate_contact_id_count", :count},
    {"allocation_status_counts", :value},
    {"effective_allocation_status_counts", :value},
    {"allocation_reason_counts", :value}
  ]

  @preserved_contact_fields [
    {"contact_ids_by_allocation_reason", :ids},
    {"allocated_contact_ids", :strings},
    {"allocated_contact_ids_by_ground_station_id", :ids},
    {"returned_allocated_contact_ids", :strings},
    {"returned_allocated_contact_ids_by_ground_station_id", :ids},
    {"deferred_contact_ids", :strings},
    {"deferred_contact_ids_by_ground_station_id", :ids},
    {"blocked_contact_ids", :strings},
    {"blocked_contact_ids_by_ground_station_id", :ids},
    {"policy_blocked_contact_ids", :strings},
    {"policy_blocked_contact_ids_by_ground_station_id", :ids},
    {"review_contact_ids", :strings}
  ]

  @preserved_capacity_pack_fields [
    {"capacity_pack_status_counts", :value},
    {"capacity_pack_contact_count", :count},
    {"capacity_pack_required_capacity_fraction", :number},
    {"capacity_pack_contact_ids_by_status", :ids},
    {"capacity_pack_contact_ids_by_ground_station_id", :ids},
    {"capacity_pack_selected_contact_ids_by_ground_station_id", :ids},
    {"capacity_pack_deferred_contact_ids_by_ground_station_id", :ids},
    {"capacity_pack_contact_ids_by_direction", :ids},
    {"capacity_pack_selected_contact_ids_by_direction", :ids},
    {"capacity_pack_deferred_contact_ids_by_direction", :ids},
    {"capacity_pack_selected_required_capacity_fraction", :number},
    {"capacity_pack_deferred_required_capacity_fraction", :number},
    {"capacity_pack_required_capacity_fraction_by_status", :value},
    {"capacity_pack_required_capacity_fraction_by_ground_station_id", :value},
    {"capacity_pack_selected_required_capacity_fraction_by_ground_station_id", :value},
    {"capacity_pack_deferred_required_capacity_fraction_by_ground_station_id", :value},
    {"capacity_pack_required_capacity_fraction_by_direction", :value},
    {"capacity_pack_selected_required_capacity_fraction_by_direction", :value},
    {"capacity_pack_deferred_required_capacity_fraction_by_direction", :value},
    {"required_capacity_fraction_source_counts", :value},
    {"required_capacity_fraction_contact_ids_by_source", :ids},
    {"reduced_capacity_packed_contact_ids", :strings},
    {"reduced_capacity_deferred_contact_ids", :strings},
    {"reduced_capacity_pack_group_count", :count},
    {"reduced_capacity_pack_status_counts", :value},
    {"capacity_pack_group_ids", :strings},
    {"capacity_pack_group_ids_by_status", :ids}
  ]

  @preserved_reservation_conflict_fields [
    {"reservation_conflict_contact_ids", :strings},
    {"reservation_conflict_match_status_counts", :value},
    {"reservation_conflict_contact_ids_by_match_status", :ids},
    {"reservation_conflict_reservation_ids_by_match_status", :ids},
    {"reservation_conflict_contact_ids_by_direction", :ids}
  ]

  @preserved_station_reservation_fields [
    {"station_reservation_match_status_counts", :value},
    {"station_reservation_status_counts", :value},
    {"station_reserved_by_counts", :value},
    {"station_reservation_ids", :strings},
    {"station_reservation_contact_ids_by_match_status", :ids},
    {"station_reservation_contact_ids_by_status", :ids},
    {"station_reservation_contact_ids_by_reserved_by", :ids},
    {"station_reservation_ids_by_status", :ids},
    {"station_reservation_ids_by_reserved_by", :ids},
    {"station_reservation_expires_at_s", :numbers},
    {"station_reservation_expiration_now_s", :number},
    {"station_reservation_expiration_status_counts", :value},
    {"station_reservation_active_contact_count", :count},
    {"station_reservation_expired_contact_count", :count},
    {"station_reservation_declared_expiration_contact_count", :count},
    {"station_reservation_missing_expiration_contact_count", :count},
    {"earliest_station_reservation_expires_at_s", :number},
    {"station_reservation_contact_ids_by_expiration_status", :ids},
    {"station_reservation_ids_by_expiration_status", :ids}
  ]

  @preserved_station_pressure_fields [
    {"station_pressure_contact_count", :count},
    {"station_pressure_review_contact_count", :count},
    {"station_pressure_contact_ids", :present_strings},
    {"station_pressure_contact_ids_by_ground_station_id", :ids},
    {"station_pressure_contact_ids_by_ground_station", :ids},
    {"station_pressure_contact_ids_by_availability", :ids},
    {"station_pressure_contact_ids_by_precedence_availability", :ids},
    {"station_pressure_contact_ids_by_precedence_rank", :ids},
    {"station_pressure_contact_ids_by_status", :ids},
    {"station_pressure_contact_ids_by_direction", :ids}
  ]

  @preserved_provider_reservation_fields [
    {"provider_reservation_request_contact_ids", :strings},
    {"provider_reservation_review_contact_ids", :strings},
    {"provider_reservation_no_request_contact_ids", :strings},
    {"provider_reservation_request_contact_ids_by_ground_station_id", :ids},
    {"provider_reservation_review_contact_ids_by_ground_station_id", :ids},
    {"provider_reservation_no_request_contact_ids_by_direction", :ids},
    {"provider_reservation_request_contact_ids_by_direction", :ids},
    {"provider_reservation_review_contact_ids_by_direction", :ids}
  ]

  @preserved_provider_reservation_match_status_fields [
    {"provider_reservation_request_contact_ids_by_match_status", :ids},
    {"provider_reservation_review_contact_ids_by_match_status", :ids},
    {"provider_reservation_request_ids_by_match_status", :ids},
    {"provider_reservation_review_ids_by_match_status", :ids}
  ]

  # Input summary

  def report_input_summary([]), do: nil

  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    sources
    |> source_fields(reports)
    |> Map.put("direction_routing", DirectionRouting.fields(reports))
    |> Map.merge(merged_fields(reports, @station_reservation_fields))
    |> Map.merge(merged_fields(reports, @allocation_fields))
    |> Map.merge(merged_fields(reports, @capacity_pack_fields))
    |> Map.merge(merged_fields(reports, @station_pressure_fields))
    |> Map.merge(merged_fields(reports, @reservation_conflict_fields))
    |> StationPressureRoutingCorrelation.fields()
    |> ReservationConflictCorrelation.fields()
    |> Map.merge(merged_fields(reports, @provider_reservation_fields))
    |> then(&Map.merge(&1, DirectionRouting.direction_fields_from_summary(&1)))
    |> CountMapCorrelation.fields()
    |> RowCountCorrelation.fields()
    |> OutcomeIdentityCorrelation.fields()
    |> ResourceBlockingCorrelation.fields()
    |> BlockedInputIdentityCorrelation.fields()
    |> ReasonIdentityCorrelation.fields()
    |> ReviewIdentityCorrelation.fields()
    |> StationPressureReviewCorrelation.fields()
    |> compact_map()
  end

  defp source_fields(sources, reports) do
    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "contact_allocation_report.v1",
      "count" => length(sources),
      "source_summary_model_counts" => count_report_field_values(reports, "source_summary_model"),
      "source_summary_schema_contract_counts" =>
        count_report_field_values(reports, "source_summary_schema_contract"),
      "source_artifact_type_counts" => count_report_field_values(reports, "source_artifact_type"),
      "trust_boundary_status" =>
        if(trust_boundaries(reports) == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries(reports)
    }
    |> Map.merge(
      Map.new(@source_summary_schema_contracts, fn {field, contract} ->
        {field, source_summary_schema_contract(reports, contract)}
      end)
    )
  end

  defp trust_boundaries(reports) when is_list(reports) do
    reports
    |> Enum.flat_map(&report_trust_boundaries/1)
    |> normalize_trust_boundaries()
  end

  defp report_trust_boundaries(%{"rows" => rows} = report) when is_list(rows) do
    row_trust_boundaries =
      rows
      |> Enum.map(&EncodedValue.stringify_keys_with_keyword_maps/1)
      |> Enum.map(&row_trust_boundary/1)

    row_trust_boundaries ++ source_report_trust_boundaries([report])
  end

  defp report_trust_boundaries(%{} = report), do: source_report_trust_boundaries([report])

  defp row_trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      Map.get(row, "resource_trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      get_in(row, ["source_contact_allocation", "trust_boundary"]) ||
      get_in(row, ["source_contact_allocation", "provenance", "trust_boundary"]) ||
      get_in(row, ["source_resource_suppression", "resource_trust_boundary"]) ||
      get_in(row, ["source_resource_suppression", "resource_provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

  defp source_summary_schema_contract(reports, expected_contract) do
    reports
    |> Enum.map(&Map.get(&1, "source_summary_schema_contract"))
    |> Enum.filter(&(&1 == expected_contract))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      _contracts -> nil
    end
  end

  defp merged_fields(reports, specs) do
    specs
    |> Map.new(fn {field, merge, reader} -> {field, merged(merge, reports, reader)} end)
    |> compact_map()
  end

  defp merged(:count, reports, reader), do: sum_report_count(reports, reader)
  defp merged(:counts, reports, reader), do: reports |> Enum.map(reader) |> merge_count_maps()

  defp merged(:positive_counts, reports, reader) do
    reports
    |> Enum.map(reader)
    |> Enum.map(&CountMapCorrelation.positive_counts/1)
    |> merge_count_maps()
  end

  defp merged(:strings, reports, reader), do: reports |> Enum.map(reader) |> merge_string_lists()
  defp merged(:ids, reports, reader), do: reports |> Enum.map(reader) |> merge_string_list_maps()

  defp merged(:nested_ids, reports, reader),
    do: reports |> Enum.map(reader) |> merge_nested_string_list_maps()

  defp merged(:fraction, reports, reader), do: sum_report_numeric_values(reports, reader)

  defp merged(:fractions, reports, reader),
    do: reports |> Enum.map(reader) |> merge_numeric_maps()

  defp merged(:numbers, reports, reader),
    do: reports |> Enum.flat_map(&(reader.(&1) || [])) |> number_list()

  defp merged(:min, reports, reader),
    do: reports |> Enum.map(reader) |> Enum.reject(&is_nil/1) |> Enum.min(fn -> nil end)

  # Summary artifacts as reports

  def report_from_summary(%{} = summary) do
    rows = preserved_rows(summary, "rows")
    review_rows = summary |> review_row_values() |> preserved_rows()

    %{
      "schema_contract" => "contact_allocation_report.v1",
      "model" => "preserved_contact_allocation_summary",
      "source" => Map.get(summary, "source"),
      "source_summary_model" => Map.get(summary, "model"),
      "source_summary_schema_contract" => Map.get(summary, "schema_contract"),
      "source_artifact_type" => Map.get(summary, "source_artifact_type"),
      "rows" => rows,
      "review_rows" => review_rows
    }
    |> Map.merge(%{
      "row_count" => count_or(summary, "input_contact_count", length(rows)),
      "review_row_count" => count_or(summary, "review_row_count", length(review_rows))
    })
    |> Map.merge(preserved_fields(summary, @preserved_count_fields))
    |> Map.merge(preserved_fields(summary, @preserved_contact_fields))
    |> maybe_put("provenance", Map.get(summary, "provenance"))
    |> Map.merge(preserved_fields(summary, @preserved_capacity_pack_fields))
    |> Map.put(
      "reduced_capacity_pack_groups",
      preserved_rows(summary, "reduced_capacity_pack_groups")
    )
    |> Map.merge(preserved_reservation_conflict_fields(summary))
    |> Map.merge(preserved_fields(summary, @preserved_station_reservation_fields))
    |> Map.merge(preserved_station_pressure_fields(summary))
    |> compact_map()
  end

  def report_from_provider_reservation_request_summary(%{} = summary) do
    source_rows = preserved_rows(summary, "rows")
    request_rows = preserved_rows(summary, "provider_reservation_request_rows")
    review_rows = preserved_rows(summary, "provider_reservation_review_rows")
    full_rows? = source_rows != []
    rows = if full_rows?, do: source_rows, else: request_rows ++ review_rows

    # With full rows the request summary is derived again from them.
    {summary_values, request_rows, review_rows} =
      if full_rows? do
        derived =
          CommunicationsContactAllocation.provider_reservation_request_summary(%{
            "schema_contract" => "contact_allocation_report.v1",
            "source" => Map.get(summary, "source"),
            "rows" => rows
          })

        {derived, preserved_rows(derived, "provider_reservation_request_rows"),
         preserved_rows(derived, "provider_reservation_review_rows")}
      else
        {summary, request_rows, review_rows}
      end

    %{
      "schema_contract" => "contact_allocation_report.v1",
      "model" => "preserved_contact_allocation_provider_reservation_request_summary",
      "source" => Map.get(summary, "source"),
      "source_summary_model" => Map.get(summary, "model"),
      "source_summary_schema_contract" => Map.get(summary, "schema_contract"),
      "source_summary_full_rows_present" => full_rows?,
      "source_artifact_type" => Map.get(summary, "source_artifact_type"),
      "rows" => Map.get(summary_values, "rows", rows)
    }
    |> Map.merge(provider_reservation_request_fields(summary_values, request_rows, review_rows))
    |> maybe_put("provenance", Map.get(summary, "provenance"))
    |> compact_map()
  end

  defp provider_reservation_request_fields(%{} = summary, request_rows, review_rows) do
    %{
      "provider_reservation_candidate_contact_count" =>
        count_or(
          summary,
          "provider_reservation_candidate_contact_count",
          length(request_rows) + length(review_rows)
        ),
      "provider_reservation_request_contact_count" =>
        count_or(summary, "provider_reservation_request_contact_count", length(request_rows)),
      "provider_reservation_review_contact_count" =>
        count_or(summary, "provider_reservation_review_contact_count", length(review_rows)),
      "provider_reservation_no_request_contact_count" =>
        numeric_report_count(summary, "provider_reservation_no_request_contact_count"),
      "provider_reservation_request_status" =>
        Map.get(summary, "provider_reservation_request_status")
    }
    |> Map.merge(preserved_fields(summary, @preserved_provider_reservation_fields))
    |> Map.merge(
      Map.new(~w(no_request request review), fn kind ->
        field = "provider_reservation_#{kind}_contact_ids_by_direction_and_ground_station"
        {field <> "_id", nested_id_map_fields(summary, [field <> "_id", field])}
      end)
    )
    |> Map.merge(preserved_fields(summary, @preserved_provider_reservation_match_status_fields))
  end

  defp preserved_reservation_conflict_fields(summary) do
    contact_count = ReservationConflictReport.fallback_contact_count(summary)

    summary
    |> preserved_fields(@preserved_reservation_conflict_fields)
    |> Map.put("reservation_conflict_contact_count", contact_count)
    |> Map.put(
      "reservation_conflict_contact_ids_by_direction_and_ground_station",
      nested_id_map_fields(summary, [
        "reservation_conflict_contact_ids_by_direction_and_ground_station",
        "reservation_conflict_contact_ids_by_direction_and_ground_station_id"
      ])
    )
  end

  defp preserved_station_pressure_fields(summary) do
    review_contact_ids =
      if Map.has_key?(summary, "station_pressure_review_contact_ids") do
        sorted_string_values(Map.get(summary, "station_pressure_review_contact_ids", []))
      end

    %{"station_pressure_review_contact_ids" => review_contact_ids}
    |> Map.merge(preserved_fields(summary, @preserved_station_pressure_fields))
    |> Map.put(
      "station_pressure_contact_ids_by_direction_and_ground_station",
      nested_id_map(summary, "station_pressure_contact_ids_by_direction_and_ground_station") ||
        nested_id_map(summary, "station_pressure_contact_ids_by_direction_and_ground_station_id")
    )
  end

  defp preserved_fields(summary, specs),
    do: Map.new(specs, fn {field, how} -> {field, preserved(how, summary, field)} end)

  defp preserved(:value, summary, field), do: Map.get(summary, field)
  defp preserved(:count, summary, field), do: numeric_report_count(summary, field)

  defp preserved(:number, summary, field),
    do: ValueEncoding.numeric_value(Map.get(summary, field))

  defp preserved(:numbers, summary, field), do: summary |> Map.get(field) |> number_list()
  defp preserved(:strings, summary, field), do: sorted_string_values(Map.get(summary, field, []))
  defp preserved(:ids, summary, field), do: summary |> Map.get(field) |> Report.map_value_lists()

  defp preserved(:present_strings, summary, field) do
    if Map.has_key?(summary, field), do: summary |> Map.get(field) |> sorted_string_values()
  end

  defp preserved_rows(summary, field) do
    summary
    |> Map.get(field, [])
    |> preserved_rows()
  end

  defp preserved_rows(rows) do
    rows
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&EncodedValue.stringify_keys_with_keyword_maps/1)
  end

  defp review_row_values(summary),
    do: Map.get(summary, "review_rows") || Map.get(summary, "reservation_review_rows") || []

  defp nested_id_map(summary, field),
    do: summary |> Map.get(field) |> Report.nested_map_value_lists()

  defp nested_id_map_fields(summary, fields),
    do: fields |> Enum.map(&Map.get(summary, &1)) |> merge_nested_string_list_maps()

  defp count_or(summary, field, fallback_count) do
    case numeric_report_count(summary, field) do
      0 -> fallback_count
      count -> count
    end
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  # Numbers de-duplicated and sorted (nested lists flattened), nil when none.
  defp number_list(nil), do: nil

  defp number_list(values) when is_list(values) do
    values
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

  defp number_list(value), do: number_list([value])
end
