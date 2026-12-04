defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactContentionResolution do
  @moduledoc false
  # Summarizes the `contact_contention_resolution_report.v1` inputs of a candidate refresh.

  alias __MODULE__.Report
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      merge_count_maps: 1,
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

  # Contact id maps keep only the keys a report's lineage vouches for, and only
  # the contact ids it lists in the given contact id field.
  @lineage_maps [
    {"selected_contact_ids_by_group_id", {:groups, "recommendation_group_ids"},
     "selected_contact_ids"},
    {"deferred_contact_ids_by_group_id", {:groups, "recommendation_group_ids"},
     "deferred_contact_ids"},
    {"review_contact_ids_by_group_id", {:recommended_groups, "review_group_ids"},
     "review_contact_ids"},
    {"selected_contact_ids_by_selection_reason", {:counted, "selection_reason_counts"},
     "selected_contact_ids"},
    {"selected_contact_ids_by_resource_scope", {:counted, "resource_scope_counts"},
     "selected_contact_ids"},
    {"deferred_contact_ids_by_resource_scope", {:counted, "resource_scope_counts"},
     "deferred_contact_ids"},
    {"review_contact_ids_by_resource_scope", {:counted, "resource_scope_counts"},
     "review_contact_ids"}
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    source = %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => contract(reports),
      "count" => length(sources),
      "source_summary_model_counts" => count_report_field_values(reports, "source_summary_model"),
      "source_summary_schema_contract_counts" =>
        count_report_field_values(reports, "source_summary_schema_contract"),
      "source_artifact_type_counts" => count_report_field_values(reports, "source_artifact_type"),
      "trust_boundary_status" => trust_boundary_status(reports),
      "trust_boundaries" => trust_boundaries(reports)
    }

    recommendations = %{
      "row_count" => sum_report_count(reports, &Report.recommendation_count/1),
      "conflict_group_count" =>
        sum_report_count(reports, &numeric_report_count(&1, "conflict_group_count")),
      "recommendation_count" => sum_report_count(reports, &Report.recommendation_count/1),
      "recommendation_group_ids" => sorted_field_values(reports, "recommendation_group_ids"),
      "deferred_contact_count" => sum_report_count(reports, &Report.deferred_contact_count/1),
      "resolution_status_counts" =>
        merge_report_counts(reports, &Report.row_value_counts(&1, "resolution_status")),
      "selection_reason_counts" =>
        merge_report_counts(reports, &Report.row_value_counts(&1, "selection_reason")),
      "resource_scope_counts" =>
        merge_report_counts(reports, &Map.get(&1, "resource_scope_counts", %{}))
    }

    directions = direction_fields(reports)

    contacts = %{
      "selected_contact_ids" =>
        merge_string_lists(Enum.map(reports, &contact_ids(&1, :selected))),
      "deferred_contact_ids" =>
        merge_string_lists(Enum.map(reports, &contact_ids(&1, :deferred))),
      "review_contact_ids" => sorted_field_values(reports, "review_contact_ids")
    }

    lineage_maps =
      Map.new(@lineage_maps, fn {field, keys, contact_id_field} ->
        {field, merge_report_id_maps(reports, &lineage_map(&1, field, keys, contact_id_field))}
      end)

    station_maps = Map.new([:selected, :deferred], &station_contact_ids(reports, &1))

    review = %{
      "review_recommendation_count" =>
        sum_report_count(reports, &numeric_report_count(&1, "review_recommendation_count")),
      "review_group_ids" => recommended_group_ids(reports, "review_group_ids"),
      "ambiguous_group_ids" => recommended_group_ids(reports, "ambiguous_group_ids"),
      "ambiguous_duplicate_contact_ids" =>
        sorted_field_values(reports, "ambiguous_duplicate_contact_ids"),
      "ambiguous_duplicate_contact_ids_by_group_id" =>
        merge_report_id_maps(
          reports,
          &lineage_map(
            &1,
            "ambiguous_duplicate_contact_ids_by_group_id",
            {:recommended_groups, "ambiguous_group_ids"},
            "ambiguous_duplicate_contact_ids"
          )
        ),
      "required_operator_action_counts" =>
        merge_report_counts(reports, &Report.required_action_counts/1),
      "review_contact_ids_by_action" =>
        merge_report_id_maps(reports, fn report ->
          values = Map.get(report, "review_contact_ids_by_action")
          counts = Report.required_action_counts(report)
          take_counted_keys(values, counts, Map.get(report, "review_contact_ids"))
        end)
    }

    source
    |> Map.merge(recommendations)
    |> Map.merge(directions)
    |> Map.merge(contacts)
    |> Map.merge(lineage_maps)
    |> Map.merge(station_maps)
    |> Map.merge(review)
    |> Map.merge(capacity_fields(reports))
    |> compact_map()
  end

  @doc "Turns a preserved `contact_contention_resolution_summary.v1` back into a report."
  def report_from_summary(%{} = summary) do
    summary = EncodedValue.stringify_keys_with_keyword_maps(summary)

    summary
    |> Map.put_new("recommendations", [])
    |> Map.put_new("required_operator_action_counts", Map.get(summary, "action_counts"))
    |> Map.put("source_summary_schema_contract", Map.get(summary, "schema_contract"))
    |> Map.put("source_summary_model", Map.get(summary, "model"))
    |> Map.put("source_artifact_type", Map.get(summary, "source_artifact_type"))
    |> Map.put("trust_boundary", Map.get(summary, "trust_boundary"))
  end

  @doc "Routing per direction: its positive contact count and its contact ids."
  def direction_routing(direction_counts, contact_ids_by_direction) do
    direction_counts = map_or_empty(direction_counts)
    contact_ids_by_direction = map_or_empty(contact_ids_by_direction)

    [Map.keys(direction_counts), Map.keys(contact_ids_by_direction)]
    |> List.flatten()
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Map.new(fn direction ->
      route =
        compact_map(%{
          "contact_count" => Map.get(direction_counts, direction),
          "contact_ids" => Map.get(contact_ids_by_direction, direction, [])
        })

      {direction, route}
    end)
    |> non_empty_map()
  end

  # Report values

  defp direction_fields(reports) do
    report_fields =
      Enum.map(reports, fn report ->
        direction_counts = Report.direction_counts(report)
        allowed_contact_ids = allowed_contact_ids(report)

        contact_ids_by_direction =
          report
          |> Report.contact_ids_by_direction()
          |> take_counted_keys(direction_counts, allowed_contact_ids)

        {direction_counts, contact_ids_by_direction}
      end)

    direction_counts = report_fields |> Enum.map(&elem(&1, 0)) |> merge_count_maps()
    contact_ids_by_direction = report_fields |> Enum.map(&elem(&1, 1)) |> merge_string_list_maps()

    %{
      "direction_counts" => direction_counts,
      "contact_ids_by_direction" => contact_ids_by_direction,
      "direction_routing" =>
        direction_routing(positive_counts(direction_counts), contact_ids_by_direction)
    }
  end

  defp station_contact_ids(reports, status) do
    {"#{status}_contact_ids_by_ground_station",
     merge_report_id_maps(reports, fn report ->
       report
       |> Report.contact_ids_by_station(status)
       |> filter_contact_ids(contact_ids(report, status))
     end)}
  end

  defp capacity_fields(reports) do
    scalars = %{
      "capacity_pack_required_capacity_fraction" => fraction_sum(reports, :all),
      "capacity_pack_selected_required_capacity_fraction" => fraction_sum(reports, :selected),
      "capacity_pack_deferred_required_capacity_fraction" => fraction_sum(reports, :deferred)
    }

    maps = %{
      "capacity_pack_required_capacity_fraction_by_ground_station" =>
        fraction_by_station(reports, :all),
      "capacity_pack_selected_required_capacity_fraction_by_ground_station" =>
        fraction_by_station(reports, :selected),
      "capacity_pack_deferred_required_capacity_fraction_by_ground_station" =>
        fraction_by_station(reports, :deferred),
      "capacity_pack_required_capacity_fraction_by_status" => fraction_by_status(reports),
      "required_capacity_fraction_source_counts" =>
        merge_report_counts(
          reports,
          &Map.get(&1, "required_capacity_fraction_source_counts", %{})
        ),
      "required_capacity_fraction_contact_ids_by_source" =>
        merge_report_id_maps(reports, fn report ->
          values = Map.get(report, "required_capacity_fraction_contact_ids_by_source")
          counts = Map.get(report, "required_capacity_fraction_source_counts")
          take_counted_keys(values, counts, allowed_contact_ids(report))
        end)
    }

    Map.merge(scalars, maps)
  end

  defp fraction_sum(reports, status),
    do: sum_report_numeric_values(reports, &Report.required_fraction(&1, status))

  # A per-station breakdown counts only when it adds up to the report's total.
  defp fraction_by_station(reports, status) do
    reports
    |> Enum.map(fn report ->
      values = report |> Report.required_fraction_by_station(status) |> numeric_map(:all_keys)
      total = Report.required_fraction(report, status)

      if is_number(total) and numeric_map_sum(values) == total, do: values, else: %{}
    end)
    |> merge_numeric_maps()
  end

  defp fraction_by_status(reports) do
    reports
    |> Enum.map(fn report ->
      values =
        report
        |> Map.get("capacity_pack_required_capacity_fraction_by_status")
        |> numeric_map(["selected", "deferred"])

      total = Report.required_fraction(report, :all)
      selected_total = Report.required_fraction(report, :selected)
      deferred_total = Report.required_fraction(report, :deferred)

      if is_number(total) and is_number(selected_total) and is_number(deferred_total) and
           numeric_map_sum(values) == total and
           Map.get(values, "selected", 0) == selected_total and
           Map.get(values, "deferred", 0) == deferred_total do
        values
      else
        %{}
      end
    end)
    |> merge_numeric_maps()
  end

  defp contact_ids(report, status), do: Report.contact_ids(report, status)

  defp allowed_contact_ids(report),
    do: List.wrap(contact_ids(report, :selected)) ++ List.wrap(contact_ids(report, :deferred))

  defp lineage_map(report, field, {:groups, group_field}, contact_id_field) do
    case {Map.get(report, field), Map.get(report, group_field)} do
      {%{} = values, group_ids} when is_list(group_ids) ->
        values
        |> Map.take(group_ids)
        |> filter_contact_ids(Map.get(report, contact_id_field))

      _values ->
        %{}
    end
  end

  defp lineage_map(report, field, {:recommended_groups, group_field}, contact_id_field) do
    case {
      Map.get(report, field),
      Map.get(report, group_field),
      Map.get(report, "recommendation_group_ids")
    } do
      {%{} = values, group_ids, recommendation_group_ids}
      when is_list(group_ids) and is_list(recommendation_group_ids) ->
        values
        |> Map.take(Enum.filter(group_ids, &(&1 in recommendation_group_ids)))
        |> filter_contact_ids(Map.get(report, contact_id_field))

      _values ->
        %{}
    end
  end

  defp lineage_map(report, field, {:counted, count_field}, contact_id_field) do
    take_counted_keys(
      Map.get(report, field),
      Map.get(report, count_field),
      Map.get(report, contact_id_field)
    )
  end

  # Group ids that are also recommendation group ids.
  defp recommended_group_ids(reports, field) do
    reports
    |> Enum.flat_map(fn report ->
      values = Map.get(report, field, [])
      recommendation_group_ids = Map.get(report, "recommendation_group_ids", [])

      if is_list(values) and is_list(recommendation_group_ids),
        do: Enum.filter(values, &(&1 in recommendation_group_ids)),
        else: []
    end)
    |> sorted_string_values()
    |> non_empty_list()
  end

  # Keys with a positive integer count, holding only the allowed contact ids.
  defp take_counted_keys(%{} = values, %{} = counts, allowed_contact_ids) do
    positive_count_keys = for {key, count} <- counts, is_integer(count) and count > 0, do: key

    values
    |> Map.take(positive_count_keys)
    |> filter_contact_ids(allowed_contact_ids)
  end

  defp take_counted_keys(_values, _counts, _allowed_contact_ids), do: %{}

  defp filter_contact_ids(%{} = values_by_key, allowed_contact_ids) do
    allowed_contact_ids = MapSet.new(List.wrap(allowed_contact_ids))

    Enum.reduce(values_by_key, %{}, fn {key, contact_ids}, filtered ->
      contact_ids =
        contact_ids |> List.wrap() |> Enum.filter(&MapSet.member?(allowed_contact_ids, &1))

      case contact_ids do
        [] -> filtered
        contact_ids -> Map.put(filtered, key, contact_ids)
      end
    end)
  end

  defp filter_contact_ids(_values_by_key, _allowed_contact_ids), do: %{}

  defp merge_report_counts(reports, value_fun),
    do: reports |> Enum.map(value_fun) |> merge_count_maps()

  defp merge_report_id_maps(reports, value_fun),
    do: reports |> Enum.map(value_fun) |> merge_string_list_maps()

  defp sorted_field_values(reports, field) do
    reports
    |> Enum.flat_map(&Map.get(&1, field, []))
    |> sorted_string_values()
    |> non_empty_list()
  end

  defp numeric_map(%{} = values, allowed_keys) do
    Enum.reduce(values, %{}, fn {key, value}, normalized ->
      value = ValueEncoding.numeric_value(value)

      if (allowed_keys == :all_keys or key in allowed_keys) and is_number(value) and value >= 0 do
        Map.put(normalized, key, value)
      else
        normalized
      end
    end)
  end

  defp numeric_map(_values, _allowed_keys), do: %{}

  defp numeric_map_sum(values), do: values |> Map.values() |> Enum.sum()

  defp positive_counts(%{} = counts),
    do: Map.filter(counts, fn {_key, count} -> is_integer(count) and count > 0 end)

  defp positive_counts(_counts), do: %{}

  # Source values

  defp contract(reports) do
    reports
    |> Enum.map(
      &(Map.get(&1, "source_summary_schema_contract") || Map.get(&1, "schema_contract"))
    )
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      [] -> nil
      _contracts -> "contact_contention_resolution_report.v1"
    end
  end

  defp trust_boundary_status(reports) do
    case trust_boundaries(reports) do
      [] -> "missing"
      _trust_boundaries -> "declared"
    end
  end

  defp trust_boundaries(reports) do
    reports
    |> Enum.flat_map(&report_trust_boundaries/1)
    |> normalize_trust_boundaries()
  end

  defp report_trust_boundaries(reports) when is_list(reports), do: trust_boundaries(reports)

  defp report_trust_boundaries(%{"recommendations" => recommendations} = report)
       when is_list(recommendations) do
    row_trust_boundaries =
      recommendations
      |> Enum.map(&EncodedValue.stringify_keys_with_keyword_maps/1)
      |> Enum.map(&recommendation_trust_boundary/1)

    row_trust_boundaries ++ source_report_trust_boundaries([report])
  end

  defp report_trust_boundaries(%{} = report), do: source_report_trust_boundaries([report])
  defp report_trust_boundaries(_report), do: []

  defp recommendation_trust_boundary(recommendation) do
    Map.get(recommendation, "trust_boundary") ||
      get_in(recommendation, ["provenance", "trust_boundary"]) ||
      get_in(recommendation, ["source_recommendation", "trust_boundary"]) ||
      get_in(recommendation, ["source_recommendation", "provenance", "trust_boundary"]) ||
      recommendation["_source_report_trust_boundary"]
  end

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_map), do: %{}

  defp non_empty_list([]), do: nil
  defp non_empty_list(list), do: list

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
