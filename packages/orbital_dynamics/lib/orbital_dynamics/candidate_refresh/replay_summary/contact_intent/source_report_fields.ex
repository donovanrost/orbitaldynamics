defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactIntent.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactIntent.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @family "contact_intent"
  @prefix "source_report_contact_intent_"

  @pressure_fields ~w(
    branch_local_contact_intent_pressure branch_local_station_feedback_pressure
    branch_local_capacity_pack_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"capacity_pack_required_contact_count", :count, "capacity_pack_required_contact_count"},
    {"capacity_pack_required_capacity_fraction", :numeric_sum,
     "capacity_pack_required_capacity_fraction"},
    {"required_capacity_fraction_source_counts", :merge_count_maps,
     "required_capacity_fraction_source_counts"},
    {"required_capacity_fraction_contact_ids_by_source", :merge_string_list_maps,
     "required_capacity_fraction_contact_ids_by_source"},
    {"capacity_pack_contact_ids_by_ground_station", :merge_string_list_maps,
     "capacity_pack_contact_ids_by_ground_station"},
    {"capacity_pack_contact_ids_by_direction", :merge_string_list_maps,
     "capacity_pack_contact_ids_by_direction"},
    {"contact_ids_by_ground_station", :merge_string_list_maps, "contact_ids_by_ground_station"},
    {"directions", :field, "directions"},
    {"direction_counts", :merge_count_maps, "direction_counts"},
    {"contact_ids_by_direction", :merge_string_list_maps, "contact_ids_by_direction"},
    {"direction_routing", :field, "direction_routing"},
    {"station_feedback_count", :count, "station_feedback_count"},
    {"station_calendar_status_counts", :merge_count_maps, "station_calendar_status_counts"},
    {"cadence_import_status_counts", :merge_count_maps, "cadence_import_status_counts"},
    {"policy_classification_counts", :merge_count_maps, "policy_classification_counts"}
  ]

  # {field, merge}: merges the engine does not provide (per-key numeric sums, and
  # per-outer-key merges of nested numeric and nested string-list maps).
  @family_merged_fields [
    {"capacity_pack_required_capacity_fraction_by_ground_station", :numeric_maps},
    {"capacity_pack_required_capacity_fraction_by_direction", :numeric_maps},
    {"capacity_pack_required_capacity_fraction_by_direction_and_ground_station",
     :nested_numeric_maps},
    {"capacity_pack_contact_ids_by_direction_and_ground_station", :nested_string_list_maps},
    {"contact_ids_by_direction_and_ground_station", :nested_string_list_maps}
  ]

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.contact_intent",
        "contact_intent_source_report_provenance_only"
      )

    reports = source_reports |> Map.take([@family]) |> Map.values()

    source_reports
    |> SourceReportProjection.project(@family, @prefix, @summary_fields)
    |> Map.merge(
      Map.new(@family_merged_fields, fn {field, merge} ->
        {@prefix <> field, merge(merge, Enum.map(reports, &Map.get(&1, field)))}
      end)
    )
    |> Map.merge(Map.new(@pressure_fields, &{@prefix <> &1, Map.get(summary, &1)}))
    |> ValueEncoding.compact_nil_values()
  end

  defp merge(:numeric_maps, maps), do: merge_numeric_maps(maps)
  defp merge(:nested_numeric_maps, maps), do: merge_nested_maps(maps, &merge_numeric_maps/1)

  defp merge(:nested_string_list_maps, maps),
    do: merge_nested_maps(maps, &merge_string_list_maps/1)

  defp merge_numeric_maps(numeric_maps) do
    numeric_maps
    |> Enum.reject(&(&1 in [nil, %{}]))
    |> Enum.reduce(%{}, fn numeric_map, acc ->
      Enum.reduce(numeric_map, acc, fn {key, value}, acc ->
        case ValueEncoding.numeric_value(value) do
          value when is_number(value) -> Map.update(acc, key, value, &(&1 + value))
          _value -> acc
        end
      end)
    end)
    |> non_empty_map()
  end

  defp merge_string_list_maps(list_maps) do
    list_maps
    |> Enum.reject(&(&1 in [nil, %{}]))
    |> Enum.reduce(%{}, fn list_map, acc ->
      Enum.reduce(list_map, acc, fn {key, values}, acc ->
        values =
          values
          |> list_value()
          |> Enum.reject(&(&1 in [nil, ""]))
          |> Enum.map(&to_string/1)

        Map.update(acc, to_string(key), values, &Enum.uniq(&1 ++ values))
      end)
    end)
    |> non_empty_map()
  end

  defp merge_nested_maps(nested_maps, merge_inner) do
    nested_maps
    |> Enum.reject(&(&1 in [nil, %{}]))
    |> Enum.reduce(%{}, fn nested_map, acc ->
      Enum.reduce(nested_map, acc, fn
        {outer_key, %{} = inner_map}, acc ->
          case merge_inner.([Map.get(acc, to_string(outer_key), %{}), inner_map]) do
            nil -> acc
            merged_inner -> Map.put(acc, to_string(outer_key), merged_inner)
          end

        _entry, acc ->
          acc
      end)
    end)
    |> non_empty_map()
  end

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
