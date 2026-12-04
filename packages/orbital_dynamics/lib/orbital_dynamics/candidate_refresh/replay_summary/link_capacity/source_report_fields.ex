defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.LinkCapacity.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.LinkCapacity.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @family "link_capacity_report"
  @prefix "source_report_link_capacity_"

  @pressure_fields ~w(
    branch_local_link_capacity_pressure branch_local_capacity_adjusted_throughput_pressure
    branch_local_downlink_shortfall_pressure branch_local_actual_throughput_pressure
  )

  @identifiers ~w(contact_ids source_window_ids station_calendar_entry_ids station_calendar_provider_entry_ids)
  @throughput ~w(capacity_adjusted_throughput_mb selected_capacity_adjusted_throughput_mb unused_capacity_adjusted_throughput_mb)
  @row_counts ~w(selected_shortfall_row_count actual_shortfall_row_count actual_throughput_row_count capacity_adjusted_throughput_row_count)

  # {field, operation}, in the order the fields have always been computed.
  @summary_fields List.flatten([
                    {"contract", :field},
                    {"count", :identity_count},
                    {"row_count", :identity_count},
                    {"paths", :identity_field},
                    for(field <- @row_counts, do: {field, :count}),
                    for(field <- @throughput, do: {"#{field}_total", :numeric_sum}),
                    for(
                      grouping <- ~w(ground_station direction),
                      field <- @throughput,
                      do: {"#{field}_by_#{grouping}", :merge_numeric_maps}
                    ),
                    for(
                      field <- ~w(ground_station_counts spacecraft_counts direction_counts),
                      do: {field, :merge_count_maps}
                    ),
                    {"directions", :field},
                    for(
                      ids <- @identifiers,
                      do: {"#{ids}_by_direction", :merge_string_list_maps}
                    ),
                    {"direction_routing", :field},
                    for(
                      grouping <- ~w(ground_station spacecraft),
                      ids <- @identifiers,
                      do: {"#{ids}_by_#{grouping}", :merge_string_list_maps}
                    ),
                    for(
                      kind <- ~w(selected actual_throughput),
                      do: [
                        {"#{kind}_contact_id_counts", :merge_count_maps}
                        | for(ids <- @identifiers, do: {"#{kind}_#{ids}", :merge_string_lists})
                      ]
                    ),
                    {"downlink_requirement_status_counts", :merge_count_maps},
                    for(
                      ids <- @identifiers,
                      do: {"#{ids}_by_requirement_status", :merge_string_list_maps}
                    )
                  ])

  def source_report_summary_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.link_capacity_report",
        "link_capacity_source_report_provenance_only"
      )

    Map.new(@pressure_fields, &{@prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(
      Map.new(@summary_fields, fn {field, operation} ->
        {@prefix <> field, value(operation, source_reports, field)}
      end)
    )
  end

  # SourceReportProjection has no numeric-map merge: numeric values are added per key,
  # keeping keys as given and skipping values that are not numeric.
  defp value(:merge_numeric_maps, source_reports, field) do
    source_reports
    |> Map.take([@family])
    |> Map.values()
    |> Enum.map(&Map.get(&1, field))
    |> Enum.reject(&(&1 in [nil, %{}]))
    |> Enum.reduce(%{}, fn numeric_map, acc ->
      Enum.reduce(numeric_map, acc, fn {key, value}, acc ->
        case ValueEncoding.numeric_value(value) do
          value when is_number(value) -> Map.update(acc, key, value, &(&1 + value))
          _value -> acc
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
end
