defmodule Orbital.CampaignEvidence.Families.ContactContentionResolution.Summary do
  @moduledoc """
  The summary declaration of the `contact_contention_resolution_report.v2` reports of a candidate
  refresh (see `Orbital.Lineage.Summary`). `__MODULE__.Report` reads one report; the contact id
  maps are kept only for the groups, counts and contact ids the report's lineage vouches for.
  """

  alias __MODULE__.Report
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1, numeric_report_count: 2]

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

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:derived, "contact_contention_resolution_report.v2"},
        trust: {:report, [{:fun, &recommendation_trust_boundaries/1}]}
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &Report.recommendation_count/1},
           {"conflict_group_count", :sum_count,
            &numeric_report_count(&1, "conflict_group_count")},
           {"recommendation_count", :sum_count, &Report.recommendation_count/1},
           {"recommendation_group_ids", :strings, "recommendation_group_ids"},
           {"deferred_contact_count", :sum_count, &Report.deferred_contact_count/1},
           {"resolution_status_counts", :count_maps,
            &Report.row_value_counts(&1, "resolution_status")},
           {"selection_reason_counts", :count_maps,
            &Report.row_value_counts(&1, "selection_reason")},
           {"resource_scope_counts", :count_maps, "resource_scope_counts"},
           {"direction_counts", :count_maps, &Report.direction_counts/1},
           {"contact_ids_by_direction", :string_lists, &direction_contact_ids/1},
           {"selected_contact_ids", :strings, &contact_ids(&1, :selected)},
           {"deferred_contact_ids", :strings, &contact_ids(&1, :deferred)},
           {"review_contact_ids", :strings, "review_contact_ids"},
           {"review_recommendation_count", :sum_count,
            &numeric_report_count(&1, "review_recommendation_count")},
           {"review_group_ids", :strings, &recommended_group_ids(&1, "review_group_ids")},
           {"ambiguous_group_ids", :strings, &recommended_group_ids(&1, "ambiguous_group_ids")},
           {"ambiguous_duplicate_contact_ids", :strings, "ambiguous_duplicate_contact_ids"},
           {"ambiguous_duplicate_contact_ids_by_group_id", :string_lists,
            &lineage_map(
              &1,
              "ambiguous_duplicate_contact_ids_by_group_id",
              {:recommended_groups, "ambiguous_group_ids"},
              "ambiguous_duplicate_contact_ids"
            )},
           {"required_operator_action_counts", :count_maps, &Report.required_action_counts/1},
           {"review_contact_ids_by_action", :string_lists,
            &take_counted_keys(
              Map.get(&1, "review_contact_ids_by_action"),
              Report.required_action_counts(&1),
              Map.get(&1, "review_contact_ids")
            )},
           {"capacity_pack_required_capacity_fraction", :sum_number,
            &Report.required_fraction(&1, :all)},
           {"capacity_pack_selected_required_capacity_fraction", :sum_number,
            &Report.required_fraction(&1, :selected)},
           {"capacity_pack_deferred_required_capacity_fraction", :sum_number,
            &Report.required_fraction(&1, :deferred)},
           {"capacity_pack_required_capacity_fraction_by_ground_station", :numeric_maps,
            &fraction_by_station(&1, :all)},
           {"capacity_pack_selected_required_capacity_fraction_by_ground_station", :numeric_maps,
            &fraction_by_station(&1, :selected)},
           {"capacity_pack_deferred_required_capacity_fraction_by_ground_station", :numeric_maps,
            &fraction_by_station(&1, :deferred)},
           {"capacity_pack_required_capacity_fraction_by_status", :numeric_maps,
            &fraction_by_status/1},
           {"required_capacity_fraction_source_counts", :count_maps,
            "required_capacity_fraction_source_counts"},
           {"required_capacity_fraction_contact_ids_by_source", :string_lists,
            &take_counted_keys(
              Map.get(&1, "required_capacity_fraction_contact_ids_by_source"),
              Map.get(&1, "required_capacity_fraction_source_counts"),
              allowed_contact_ids(&1)
            )}
         ] ++
           for(
             {field, keys, contact_id_field} <- @lineage_maps,
             do: {field, :string_lists, &lineage_map(&1, field, keys, contact_id_field)}
           ) ++
           for(
             status <- [:selected, :deferred],
             do:
               {"#{status}_contact_ids_by_ground_station", :string_lists,
                &(&1
                  |> Report.contact_ids_by_station(status)
                  |> filter_contact_ids(contact_ids(&1, status)))}
           )},
        {:merge,
         fn fields ->
           %{
             "direction_routing" =>
               direction_routing(
                 positive_counts(fields["direction_counts"]),
                 fields["contact_ids_by_direction"]
               )
           }
         end}
      ]
    }
  end

  @doc "Turns a preserved `contact_contention_resolution_summary.v2` back into a report."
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

  defp direction_contact_ids(report) do
    report
    |> Report.contact_ids_by_direction()
    |> take_counted_keys(Report.direction_counts(report), allowed_contact_ids(report))
  end

  # A per-station breakdown counts only when it adds up to the report's total.
  defp fraction_by_station(report, status) do
    values = report |> Report.required_fraction_by_station(status) |> numeric_map(:all_keys)
    total = Report.required_fraction(report, status)

    if is_number(total) and numeric_map_sum(values) == total, do: values, else: %{}
  end

  defp fraction_by_status(report) do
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
  defp recommended_group_ids(report, field) do
    values = Map.get(report, field, [])
    recommendation_group_ids = Map.get(report, "recommendation_group_ids", [])

    if is_list(values) and is_list(recommendation_group_ids),
      do: Enum.filter(values, &(&1 in recommendation_group_ids)),
      else: []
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

  defp recommendation_trust_boundaries(%{"recommendations" => recommendations})
       when is_list(recommendations) do
    recommendations
    |> Enum.map(&EncodedValue.stringify_keys_with_keyword_maps/1)
    |> Enum.map(&recommendation_trust_boundary/1)
  end

  defp recommendation_trust_boundaries(_report), do: []

  defp recommendation_trust_boundary(recommendation) do
    Map.get(recommendation, "trust_boundary") ||
      get_in(recommendation, ["provenance", "trust_boundary"]) ||
      get_in(recommendation, ["source_recommendation", "trust_boundary"]) ||
      get_in(recommendation, ["source_recommendation", "provenance", "trust_boundary"]) ||
      recommendation["_source_report_trust_boundary"]
  end

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_map), do: %{}

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
