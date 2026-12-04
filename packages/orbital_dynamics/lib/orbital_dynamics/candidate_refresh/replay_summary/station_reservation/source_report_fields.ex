defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.StationReservation.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.StationReservation.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @family "station_reservation_report"
  @prefix "source_report_station_reservation_"

  @pressure_fields ~w(
    branch_local_station_reservation_pressure branch_local_reservation_review_pressure
    branch_local_reservation_owner_pressure branch_local_reservation_expiration_pressure
    branch_local_reservation_hold_pressure branch_local_provider_contention_pressure
    branch_local_reservation_hold_import_readiness_pressure
  )

  # Fields are declared as {suffix, operation, source field} and computed in this
  # order. Besides the SourceReportProjection operations, `:all_families_count` and
  # `:counts_by_family` read every source report family, and `:merge_numeric_lists`
  # merges numbers into a sorted, de-duplicated list.
  @evidence_fields [
    {"evidence_row_count", :all_families_count, "station_reservation_evidence_row_count"},
    {"expiration_evidence_row_count", :all_families_count,
     "station_reservation_expiration_evidence_row_count"},
    {"evidence_row_counts_by_family", :counts_by_family,
     "station_reservation_evidence_row_count"},
    {"expiration_evidence_row_counts_by_family", :counts_by_family,
     "station_reservation_expiration_evidence_row_count"},
    {"affected_contact_count", :count, "affected_contact_count"},
    {"reservation_review_count", :count, "reservation_review_count"}
  ]

  @metadata_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"source_summary_model_counts", :merge_count_maps, "source_summary_model_counts"},
    {"source_summary_schema_contract_counts", :merge_count_maps,
     "source_summary_schema_contract_counts"},
    {"source_artifact_type_counts", :merge_count_maps, "source_artifact_type_counts"},
    {"direction_counts", :merge_count_maps, "direction_counts"},
    {"contact_ids_by_direction", :merge_string_list_maps, "contact_ids_by_direction"},
    {"direction_routing", :field, "direction_routing"}
  ]

  @reservation_fields [
    {"affected_contact_ids", :merge_string_lists, "affected_contact_ids"},
    {"contact_ids_by_match_status", :merge_string_list_maps, "contact_ids_by_match_status"},
    {"contact_ids_by_status", :merge_string_list_maps, "contact_ids_by_status"},
    {"expires_at_s", :merge_numeric_lists, "reservation_expires_at_s"},
    {"earliest_expires_at_s", :numeric_min, "earliest_reservation_expires_at_s"},
    {"match_status_counts", :merge_count_maps, "station_reservation_match_status_counts"},
    {"status_counts", :merge_count_maps, "reservation_status_counts"},
    {"ids", :merge_string_lists, "reservation_ids"},
    {"ids_by_match_status", :merge_string_list_maps, "reservation_ids_by_match_status"},
    {"ids_by_status", :merge_string_list_maps, "reservation_ids_by_status"},
    {"reserved_by_counts", :merge_count_maps, "reserved_by_counts"},
    {"contact_ids_by_reserved_by", :merge_string_list_maps, "contact_ids_by_reserved_by"},
    {"ids_by_reserved_by", :merge_string_list_maps, "reservation_ids_by_reserved_by"}
  ]

  @provider_contention_fields [
    {"provider_calendar_contention_group_count", :count,
     "provider_calendar_contention_group_count"},
    {"provider_calendar_contention_group_ids", :merge_string_lists,
     "provider_calendar_contention_group_ids"},
    {"provider_calendar_contention_source_entry_ids", :merge_string_lists,
     "provider_calendar_contention_source_entry_ids"},
    {"provider_calendar_contention_provider_entry_ids", :merge_string_lists,
     "provider_calendar_contention_provider_entry_ids"},
    {"provider_calendar_contention_provider_counts", :merge_count_maps,
     "provider_calendar_contention_provider_counts"},
    {"provider_calendar_contention_ground_station_counts", :merge_count_maps,
     "provider_calendar_contention_ground_station_counts"},
    {"provider_calendar_contention_provider_entry_ids_by_provider", :merge_string_list_maps,
     "provider_calendar_contention_provider_entry_ids_by_provider"},
    {"provider_calendar_contention_provider_entry_ids_by_ground_station", :merge_string_list_maps,
     "provider_calendar_contention_provider_entry_ids_by_ground_station"},
    {"provider_calendar_contention_provider_entry_ids_by_direction", :merge_string_list_maps,
     "provider_calendar_contention_provider_entry_ids_by_direction"}
  ]

  @hold_fields [
    {"hold_count", :count, "reservation_hold_count"},
    {"affected_contact_hold_count", :count, "affected_contact_reservation_hold_count"},
    {"provider_calendar_contention_hold_count", :count,
     "provider_calendar_contention_hold_count"},
    {"hold_review_status_counts", :merge_count_maps, "reservation_hold_review_status_counts"},
    {"hold_expiration_count", :count, "reservation_hold_expiration_count"},
    {"earliest_hold_expires_at_s", :numeric_min, "earliest_reservation_hold_expires_at_s"},
    {"hold_expiration_status_counts", :merge_count_maps,
     "reservation_hold_expiration_status_counts"},
    {"hold_status_counts", :merge_count_maps, "reservation_hold_status_counts"},
    {"hold_import_readiness_status_counts", :merge_count_maps,
     "reservation_hold_import_readiness_status_counts"},
    {"hold_import_classification_counts", :merge_count_maps,
     "reservation_hold_import_classification_counts"},
    {"hold_ready_for_import_count", :count, "reservation_hold_ready_for_import_count"},
    {"hold_review_required_before_import_count", :count,
     "reservation_hold_review_required_before_import_count"},
    {"hold_no_import_required_count", :count, "reservation_hold_no_import_required_count"},
    {"hold_import_status_counts", :merge_count_maps, "reservation_hold_import_status_counts"},
    {"hold_required_import_action_counts", :merge_count_maps, "required_import_action_counts"},
    {"hold_ids", :merge_string_lists, "reservation_hold_ids"},
    {"hold_ids_by_import_status", :merge_string_list_maps,
     "reservation_hold_ids_by_import_status"},
    {"hold_ids_by_required_import_action", :merge_string_list_maps,
     "reservation_hold_ids_by_required_import_action"},
    {"hold_ids_by_expiration_status", :merge_string_list_maps,
     "reservation_hold_ids_by_expiration_status"},
    {"hold_ids_by_status", :merge_string_list_maps, "reservation_hold_ids_by_status"},
    {"hold_ids_by_reserved_by", :merge_string_list_maps, "reservation_hold_ids_by_reserved_by"},
    {"hold_ids_by_row_type", :merge_string_list_maps, "reservation_hold_ids_by_row_type"},
    {"hold_ids_by_direction", :merge_string_list_maps, "reservation_hold_ids_by_direction"},
    {"hold_contact_ids_by_import_status", :merge_string_list_maps,
     "reservation_hold_contact_ids_by_import_status"},
    {"hold_contact_ids_by_expiration_status", :merge_string_list_maps,
     "reservation_hold_contact_ids_by_expiration_status"},
    {"hold_contact_ids_by_direction", :merge_string_list_maps,
     "reservation_hold_contact_ids_by_direction"},
    {"hold_review_contact_ids", :merge_string_lists, "reservation_hold_review_contact_ids"}
  ]

  @summary_fields @evidence_fields ++
                    @metadata_fields ++
                    @reservation_fields ++ @provider_contention_fields ++ @hold_fields

  def source_report_summary_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.station_reservation_report",
        "station_reservation_source_report_provenance_only"
      )

    Map.new(@pressure_fields, &{@prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(
      Map.new(@summary_fields, fn {suffix, operation, field} ->
        {@prefix <> suffix, value(operation, source_reports, field)}
      end)
    )
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp value(:all_families_count, source_reports, field) do
    source_reports
    |> Map.values()
    |> Enum.map(&(numeric_value(Map.get(&1, field)) || 0))
    |> Enum.sum()
    |> report_count()
  end

  defp value(:counts_by_family, source_reports, field) do
    source_reports
    |> Map.new(fn {family, summary} -> {family, report_count(Map.get(summary, field))} end)
    |> Enum.reject(fn {_family, count} -> count == 0 end)
    |> Map.new()
    |> case do
      counts when map_size(counts) == 0 -> nil
      counts -> counts
    end
  end

  defp value(:merge_numeric_lists, source_reports, field) do
    source_reports
    |> Map.take([@family])
    |> Map.values()
    |> Enum.flat_map(&(Map.get(&1, field) |> List.wrap()))
    |> List.flatten()
    |> Enum.map(&numeric_value/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      numbers -> numbers
    end
  end

  defp value(operation, source_reports, field),
    do: SourceReportProjection.value(operation, source_reports, @family, field)

  defp report_count(value) do
    case numeric_value(value) do
      value when is_number(value) and value > 0 -> ceil(value)
      _value -> 0
    end
  end

  defp numeric_value(value), do: ValueEncoding.numeric_value(value)
end
