defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.StationCalendar.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.StationCalendar
  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.StationCalendar.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @family "station_calendar_report"
  @prefix "source_report_station_calendar_"

  @pressure_fields ~w(
    branch_local_station_calendar_pressure branch_local_affected_contact_pressure
    branch_local_provider_contention_pressure branch_local_station_availability_pressure
  )

  # {suffix, operation, summary field}, computed in the order below.
  # `:merge_numeric_lists` and `:merge_numeric_list_maps` are local (the projection
  # engine has no numeric list merges); the rest are `SourceReportProjection`'s.
  @identity_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"affected_contact_count", :count, "affected_contact_count"},
    {"source_summary_model_counts", :merge_count_maps, "source_summary_model_counts"},
    {"source_summary_schema_contract_counts", :merge_count_maps,
     "source_summary_schema_contract_counts"},
    {"source_artifact_type_counts", :merge_count_maps, "source_artifact_type_counts"}
  ]

  @contention_fields for {field, operation} <- [
                           {"provider_entry_ids_by_provider", :merge_string_list_maps},
                           {"provider_entry_ids_by_ground_station", :merge_string_list_maps},
                           {"provider_counts", :merge_count_maps},
                           {"ground_station_counts", :merge_count_maps},
                           {"group_count", :count},
                           {"group_ids", :merge_string_lists},
                           {"source_entry_ids", :merge_string_lists},
                           {"provider_entry_ids", :merge_string_lists},
                           {"capacity_fractions", :merge_numeric_lists},
                           {"minimum_capacity_fraction", :numeric_min},
                           {"capacity_fractions_by_provider", :merge_numeric_list_maps},
                           {"capacity_fractions_by_ground_station", :merge_numeric_list_maps},
                           {"provider_ids_by_direction", :merge_string_list_maps},
                           {"direction_counts", :merge_count_maps},
                           {"group_ids_by_direction", :merge_string_list_maps},
                           {"source_entry_ids_by_direction", :merge_string_list_maps},
                           {"provider_entry_ids_by_direction", :merge_string_list_maps},
                           {"capacity_fractions_by_direction", :merge_numeric_list_maps}
                         ],
                         field = "provider_calendar_contention_" <> field,
                         do: {field, operation, field}

  @station_fields [
                    {"affected_contact_ids", :merge_string_lists, "affected_contact_ids"},
                    {"affected_station_calendar_entry_ids", :merge_string_lists,
                     "affected_station_calendar_entry_ids"},
                    {"affected_station_reservation_ids", :merge_string_lists,
                     "affected_station_reservation_ids"},
                    {"direction_counts", :merge_count_maps, "direction_counts"},
                    {"contact_ids_by_direction", :merge_string_list_maps,
                     "contact_ids_by_direction"},
                    {"entry_ids_by_direction", :merge_string_list_maps,
                     "station_calendar_entry_ids_by_direction"},
                    {"reservation_ids_by_direction", :merge_string_list_maps,
                     "station_reservation_ids_by_direction"},
                    {"capacity_fractions_by_direction", :merge_numeric_list_maps,
                     "station_capacity_fractions_by_direction"},
                    {"direction_routing", :field, "direction_routing"},
                    {"reserved_by_counts", :merge_count_maps, "reserved_by_counts"},
                    {"contact_ids_by_reserved_by", :merge_string_list_maps,
                     "contact_ids_by_reserved_by"},
                    {"entry_ids_by_reserved_by", :merge_string_list_maps,
                     "station_calendar_entry_ids_by_reserved_by"},
                    {"reservation_ids_by_reserved_by", :merge_string_list_maps,
                     "station_reservation_ids_by_reserved_by"},
                    {"reservation_expires_at_s", :merge_numeric_lists,
                     "station_reservation_expires_at_s"},
                    {"earliest_reservation_expires_at_s", :numeric_min,
                     "earliest_station_reservation_expires_at_s"},
                    {"capacity_fractions", :merge_numeric_lists, "station_capacity_fractions"},
                    {"minimum_capacity_fraction", :numeric_min,
                     "minimum_station_capacity_fraction"}
                  ] ++
                    for(
                      {suffix, ids, operation} <- [
                        {"capacity_fractions", "station_capacity_fractions",
                         :merge_numeric_list_maps},
                        {"entry_ids", "station_calendar_entry_ids", :merge_string_list_maps},
                        {"reservation_ids", "station_reservation_ids", :merge_string_list_maps},
                        {"contact_ids", "contact_ids", :merge_string_list_maps}
                      ],
                      grouping <- ~w(status ground_station availability),
                      do: {"#{suffix}_by_#{grouping}", operation, "#{ids}_by_#{grouping}"}
                    ) ++
                    [
                      {"status_counts", :merge_count_maps, "station_calendar_status_counts"},
                      {"affected_contact_ground_station_counts", :merge_count_maps,
                       "affected_contact_ground_station_counts"},
                      {"affected_contact_availability_counts", :merge_count_maps,
                       "affected_contact_availability_counts"}
                    ]

  @precedence_fields for {field, operation} <- [
                           {"precedence_review_status_counts", :merge_count_maps},
                           {"applied_availability_counts", :merge_count_maps},
                           {"overlap_availability_counts", :merge_count_maps},
                           {"affected_contact_ids_by_applied_availability",
                            :merge_string_list_maps},
                           {"affected_contact_ids_by_overlap_availability",
                            :merge_string_list_maps},
                           {"reserved_under_higher_precedence_contact_count", :count},
                           {"reserved_under_higher_precedence_contact_ids", :merge_string_lists},
                           {"reserved_under_higher_precedence_contact_ids_by_applied_availability",
                            :merge_string_list_maps},
                           {"reserved_under_higher_precedence_reservation_ids",
                            :merge_string_lists},
                           {"reserved_under_higher_precedence_reservation_ids_by_status",
                            :merge_string_list_maps},
                           {"reserved_under_higher_precedence_reservation_ids_by_reserved_by",
                            :merge_string_list_maps},
                           {"reserved_under_higher_precedence_contact_ids_by_reservation_status",
                            :merge_string_list_maps},
                           {"reserved_under_higher_precedence_contact_ids_by_reserved_by",
                            :merge_string_list_maps}
                         ],
                         do: {field, operation, field}

  @summary_fields @identity_fields ++ @contention_fields ++ @station_fields ++ @precedence_fields

  def source_report_summary_fields(refresh_or_artifact, source_reports) do
    {station_summary, summary_source, replay_scope} =
      StationCalendar.selected_summary(refresh_or_artifact, source_reports)

    summary = Summary.summary(station_summary, summary_source, replay_scope)

    Map.new(@pressure_fields, &{@prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(
      Map.new(@summary_fields, fn {suffix, operation, field} ->
        {@prefix <> suffix, value(operation, source_reports, field)}
      end)
    )
  end

  defp value(:merge_numeric_lists, source_reports, field) do
    source_reports
    |> field_values(field)
    |> Enum.flat_map(&List.wrap/1)
    |> number_list()
  end

  defp value(:merge_numeric_list_maps, source_reports, field) do
    source_reports
    |> field_values(field)
    |> Enum.reject(&(&1 in [nil, %{}]))
    |> Enum.reduce(%{}, fn list_map, acc ->
      Enum.reduce(list_map, acc, fn {key, values}, acc ->
        case values |> List.wrap() |> number_list() do
          nil ->
            acc

          values ->
            Map.update(
              acc,
              to_string(key),
              values,
              &((&1 ++ values) |> Enum.uniq() |> Enum.sort())
            )
        end
      end)
    end)
    |> case do
      map when map_size(map) == 0 -> nil
      map -> map
    end
  end

  defp value(operation, source_reports, field),
    do: SourceReportProjection.value(operation, source_reports, @family, field)

  defp field_values(source_reports, field),
    do: source_reports |> Map.take([@family]) |> Map.values() |> Enum.map(&Map.get(&1, field))

  # Unique sorted numbers, `nil` when there are none.
  defp number_list(values) do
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
end
