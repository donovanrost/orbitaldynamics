defmodule OrbitalDynamics.CampaignEvidence.Families.ContactContentionResolution.Provenance do
  @moduledoc """
  The provenance stage of the family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  alias Orbital.Lineage.Project

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactContentionResolution,
    as: ContactContentionResolutionSummary

  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @source_count_fields ~w(source_summary_model_counts source_summary_schema_contract_counts source_artifact_type_counts)

  @station_fraction_fields ~w(capacity_pack_required_capacity_fraction_by_ground_station capacity_pack_selected_required_capacity_fraction_by_ground_station capacity_pack_deferred_required_capacity_fraction_by_ground_station)

  # Resolution fields left out of the summary when empty.
  @optional_resolution_fields ~w(
    recommendation_group_ids review_group_ids ambiguous_group_ids ambiguous_duplicate_contact_ids
    ambiguous_duplicate_contact_ids_by_group_id review_contact_ids selected_contact_ids_by_group_id
    deferred_contact_ids_by_group_id review_contact_ids_by_group_id
    selected_contact_ids_by_selection_reason resource_scope_counts
    selected_contact_ids_by_resource_scope deferred_contact_ids_by_resource_scope
    review_contact_ids_by_resource_scope review_contact_ids_by_action
  )

  # {field, keys kept, contact id fields}: keys are all of them, the listed
  # group ids, or those with a positive count.
  @resolution_maps [
    {"ambiguous_duplicate_contact_ids_by_group_id", {:groups, "ambiguous_group_ids"},
     ["ambiguous_duplicate_contact_ids"]},
    {"selected_contact_ids_by_group_id", {:groups, "recommendation_group_ids"},
     ["selected_contact_ids"]},
    {"deferred_contact_ids_by_group_id", {:groups, "recommendation_group_ids"},
     ["deferred_contact_ids"]},
    {"review_contact_ids_by_group_id", {:groups, "review_group_ids"}, ["review_contact_ids"]},
    {"selected_contact_ids_by_selection_reason", {:counted, "selection_reason_counts"},
     ["selected_contact_ids"]},
    {"selected_contact_ids_by_ground_station", :all, ["selected_contact_ids"]},
    {"deferred_contact_ids_by_ground_station", :all, ["deferred_contact_ids"]},
    {"selected_contact_ids_by_resource_scope", {:counted, "resource_scope_counts"},
     ["selected_contact_ids"]},
    {"deferred_contact_ids_by_resource_scope", {:counted, "resource_scope_counts"},
     ["deferred_contact_ids"]},
    {"review_contact_ids_by_resource_scope", {:counted, "resource_scope_counts"},
     ["review_contact_ids"]},
    {"contact_ids_by_direction", {:counted, "direction_counts"},
     ["selected_contact_ids", "deferred_contact_ids"]},
    {"review_contact_ids_by_action", {:counted, "required_operator_action_counts"},
     ["review_contact_ids"]}
  ]

  # {suffix, operation} reads the summary field named like the suffix.
  @projection_fields [
    {"source_summary_model_counts", :merge_count_maps},
    {"source_summary_schema_contract_counts", :merge_count_maps},
    {"source_artifact_type_counts", :merge_count_maps},
    {"contract", :field},
    {"count", :identity_count},
    {"row_count", :identity_count},
    {"paths", :identity_field},
    {"recommendation_count", :count},
    {"conflict_group_count", :count},
    {"review_recommendation_count", :count},
    {"recommendation_group_ids", :merge_string_lists},
    {"review_group_ids", :merge_string_lists},
    {"ambiguous_group_ids", :merge_string_lists},
    {"ambiguous_duplicate_contact_ids", :merge_string_lists},
    {"ambiguous_duplicate_contact_ids_by_group_id", :merge_string_list_maps},
    {"deferred_contact_count", :count},
    {"status_counts", :merge_count_maps, "resolution_status_counts"},
    {"selection_reason_counts", :merge_count_maps},
    {"selected_contact_ids_by_selection_reason", :merge_string_list_maps},
    {"selected_contact_ids", :merge_string_lists},
    {"selected_contact_ids_by_group_id", :merge_string_list_maps},
    {"deferred_contact_ids", :merge_string_lists},
    {"deferred_contact_ids_by_group_id", :merge_string_list_maps},
    {"review_contact_ids", :merge_string_lists},
    {"review_contact_ids_by_group_id", :merge_string_list_maps},
    {"resource_scope_counts", :merge_count_maps},
    {"selected_contact_ids_by_resource_scope", :merge_string_list_maps},
    {"deferred_contact_ids_by_resource_scope", :merge_string_list_maps},
    {"review_contact_ids_by_resource_scope", :merge_string_list_maps},
    {"selected_contact_ids_by_ground_station", :merge_string_list_maps},
    {"deferred_contact_ids_by_ground_station", :merge_string_list_maps},
    {"direction_counts", :merge_count_maps},
    {"contact_ids_by_direction", :merge_string_list_maps},
    {"direction_routing", :field},
    {"required_operator_action_counts", :merge_count_maps},
    {"review_contact_ids_by_action", :merge_string_list_maps}
  ]

  @prefix "source_report_contact_contention_resolution_"
  @capacity_pack_prefix "source_report_contact_contention_capacity_pack_"

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "contact_contention_resolution_report",
      name: "contact_contention_resolution",
      replay: %{
        contract: "contact_contention_resolution_report.v1",
        assumptions: ["contact_allocation", "candidate_selection", :import_approval],
        steps: [{:merge, &fields/1}]
      },
      projection: %{
        prefix: @prefix,
        branch: true,
        flags: [
          "branch_local_contact_contention_resolution_pressure",
          "branch_local_deferred_contact_pressure",
          "branch_local_capacity_pack_pressure",
          {"branch_local_action_pressure",
           "branch_local_contact_contention_resolution_action_pressure"}
        ],
        fields: @projection_fields
      },
      also: &capacity_pack_fields/1
    }
  end

  defp capacity_pack_fields(source_reports) do
    specs =
      for {suffix, operation} <- [
            {"required_capacity_fraction", :numeric_sum},
            {"selected_required_capacity_fraction", :numeric_sum},
            {"deferred_required_capacity_fraction", :numeric_sum},
            {"required_capacity_fraction_by_ground_station", :merge_numeric_maps},
            {"selected_required_capacity_fraction_by_ground_station", :merge_numeric_maps},
            {"deferred_required_capacity_fraction_by_ground_station", :merge_numeric_maps},
            {"required_capacity_fraction_by_status", :merge_numeric_maps}
          ],
          do: {suffix, operation, "capacity_pack_" <> suffix}

    Project.project(
      source_reports,
      "contact_contention_resolution_report",
      @capacity_pack_prefix,
      specs ++
        [
          {"required_capacity_fraction_source_counts", :merge_count_maps},
          {"required_capacity_fraction_contact_ids_by_source", :merge_string_list_maps}
        ]
    )
  end

  defp fields(resolution_summary) do
    recommendation_count = Project.integer(resolution_summary, "recommendation_count")
    deferred_contact_count = Project.integer(resolution_summary, "deferred_contact_count")

    source_count_fields =
      Map.new(
        @source_count_fields,
        &{&1, non_empty_map(Map.get(resolution_summary, &1, %{}))}
      )

    conflict_group_count = Project.integer(resolution_summary, "conflict_group_count")

    review_recommendation_count =
      Project.integer(resolution_summary, "review_recommendation_count")

    capacity = capacity_fields(resolution_summary)
    resolution = resolution_fields(resolution_summary)
    present? = &(map_size(Map.fetch!(resolution, &1)) > 0)
    listed? = &(Map.fetch!(resolution, &1) != [])

    capacity_pack_pressure = capacity_pack_pressure?(capacity)

    deferred_contact_pressure =
      deferred_contact_count > 0 or listed?.("deferred_contact_ids") or
        present?.("deferred_contact_ids_by_ground_station") or
        capacity_pack_deferred_pressure?(capacity) or
        present?.("deferred_contact_ids_by_group_id") or
        present?.("deferred_contact_ids_by_resource_scope")

    compact_resolution_pressure =
      conflict_group_count > 0 or review_recommendation_count > 0 or
        Enum.any?(
          ~w(recommendation_group_ids review_group_ids review_contact_ids ambiguous_group_ids ambiguous_duplicate_contact_ids),
          listed?
        ) or
        Enum.any?(
          ~w(ambiguous_duplicate_contact_ids_by_group_id selected_contact_ids_by_group_id
             deferred_contact_ids_by_group_id review_contact_ids_by_group_id resource_scope_counts
             selected_contact_ids_by_selection_reason selected_contact_ids_by_resource_scope
             deferred_contact_ids_by_resource_scope review_contact_ids_by_resource_scope
             review_contact_ids_by_action),
          present?
        )

    action_pressure = present?.("required_operator_action_counts")

    # resolution_status_counts is copied as-is, so map_size/1 raises on a
    # malformed value unless a count already established the pressure.
    resolution_pressure =
      recommendation_count + deferred_contact_count > 0 or
        present?.("resolution_status_counts") or present?.("selection_reason_counts") or
        compact_resolution_pressure or
        Enum.any?(~w(selected_contact_ids deferred_contact_ids), listed?) or
        Enum.any?(
          ~w(selected_contact_ids_by_ground_station deferred_contact_ids_by_ground_station),
          present?
        ) or capacity_pack_pressure or
        Enum.any?(~w(direction_counts contact_ids_by_direction direction_routing), present?) or
        action_pressure

    %{
      "conflict_group_count" => positive_or_nil(conflict_group_count),
      "recommendation_count" => recommendation_count,
      "review_recommendation_count" => positive_or_nil(review_recommendation_count),
      "deferred_contact_count" => deferred_contact_count,
      "branch_local_contact_contention_resolution_pressure" => resolution_pressure,
      "branch_local_deferred_contact_pressure" => deferred_contact_pressure,
      "branch_local_capacity_pack_pressure" => capacity_pack_pressure,
      "branch_local_contact_contention_resolution_action_pressure" => action_pressure
    }
    |> Map.merge(source_count_fields)
    |> Map.merge(resolution)
    |> Map.merge(Map.new(@optional_resolution_fields, &{&1, non_empty(resolution[&1])}))
    |> Map.merge(capacity)
  end

  # Resolution fields keep only the keys and contact ids the summary's own
  # counts, group ids and contact ids vouch for.
  defp resolution_fields(summary) do
    lists =
      Map.new(
        ~w(selected_contact_ids deferred_contact_ids review_contact_ids ambiguous_duplicate_contact_ids recommendation_group_ids),
        &{&1, list_or_empty(Map.get(summary, &1))}
      )

    counts =
      Map.new(
        ~w(selection_reason_counts resource_scope_counts direction_counts),
        &{&1, map_or_empty(Map.get(summary, &1))}
      )
      |> Map.put(
        "required_operator_action_counts",
        map_or_empty(
          Map.get(summary, "required_operator_action_counts") ||
            Map.get(summary, "action_counts")
        )
      )

    groups =
      Map.new(
        ~w(review_group_ids ambiguous_group_ids),
        &{&1,
         summary
         |> Map.get(&1, [])
         |> List.wrap()
         |> Enum.filter(fn group_id -> group_id in lists["recommendation_group_ids"] end)}
      )

    fields = lists |> Map.merge(counts) |> Map.merge(groups)

    maps =
      Map.new(@resolution_maps, fn {field, keys, contact_id_fields} ->
        values = summary |> Map.get(field) |> map_or_empty()

        values =
          case keys do
            :all -> values
            {:groups, group_field} -> Map.take(values, fields[group_field])
            {:counted, count_field} -> Map.take(values, positive_count_keys(fields[count_field]))
          end

        {field, filter_contact_ids(values, Enum.flat_map(contact_id_fields, &fields[&1]))}
      end)

    fields
    |> Map.merge(maps)
    |> Map.merge(%{
      "resolution_status_counts" => Map.get(summary, "resolution_status_counts", %{}),
      "direction_routing" =>
        ContactContentionResolutionSummary.direction_routing(
          Map.filter(counts["direction_counts"], fn {_key, count} -> positive_count?(count) end),
          maps["contact_ids_by_direction"]
        ) || %{}
    })
  end

  # Capacity pack breakdowns count only when they add up to the summary's totals.
  defp capacity_fields(summary) do
    [required, selected, deferred] =
      Enum.map(
        ~w(capacity_pack_required_capacity_fraction capacity_pack_selected_required_capacity_fraction capacity_pack_deferred_required_capacity_fraction),
        &(numeric_value(Map.get(summary, &1)) || 0.0)
      )

    source_counts = map_or_empty(Map.get(summary, "required_capacity_fraction_source_counts"))

    allowed_contact_ids =
      List.wrap(Map.get(summary, "selected_contact_ids")) ++
        List.wrap(Map.get(summary, "deferred_contact_ids"))

    contact_ids_by_source =
      summary
      |> Map.get("required_capacity_fraction_contact_ids_by_source")
      |> map_or_empty()
      |> Map.take(positive_count_keys(source_counts))
      |> filter_contact_ids(allowed_contact_ids)

    station_fractions =
      @station_fraction_fields
      |> Enum.zip([required, selected, deferred])
      |> Map.new(fn {field, total} ->
        values = summary |> Map.get(field) |> numeric_map(:all_keys)
        {field, if(numeric_map_sum(values) == total, do: values, else: %{})}
      end)

    status_fractions =
      summary
      |> Map.get("capacity_pack_required_capacity_fraction_by_status")
      |> numeric_map(["selected", "deferred"])

    status_fractions =
      if numeric_map_sum(status_fractions) == required and
           Map.get(status_fractions, "selected", 0) == selected and
           Map.get(status_fractions, "deferred", 0) == deferred,
         do: non_empty_map(status_fractions)

    Map.merge(station_fractions, %{
      "capacity_pack_required_capacity_fraction" => required,
      "capacity_pack_selected_required_capacity_fraction" => selected,
      "capacity_pack_deferred_required_capacity_fraction" => deferred,
      "capacity_pack_required_capacity_fraction_by_status" => status_fractions,
      "required_capacity_fraction_source_counts" => non_empty_map(source_counts),
      "required_capacity_fraction_contact_ids_by_source" => non_empty_map(contact_ids_by_source)
    })
  end

  defp capacity_pack_pressure?(capacity) do
    capacity["capacity_pack_required_capacity_fraction"] +
      capacity["capacity_pack_selected_required_capacity_fraction"] +
      capacity["capacity_pack_deferred_required_capacity_fraction"] > 0.0 or
      Enum.any?(@station_fraction_fields, &(map_size(capacity[&1]) > 0)) or
      Enum.any?(
        ~w(capacity_pack_required_capacity_fraction_by_status required_capacity_fraction_source_counts required_capacity_fraction_contact_ids_by_source),
        &(map_size(capacity[&1] || %{}) > 0)
      )
  end

  defp capacity_pack_deferred_pressure?(capacity) do
    capacity["capacity_pack_deferred_required_capacity_fraction"] > 0.0 or
      map_size(capacity["capacity_pack_deferred_required_capacity_fraction_by_ground_station"]) >
        0
  end

  defp filter_contact_ids(values_by_key, allowed_contact_ids) do
    allowed_contact_ids = MapSet.new(allowed_contact_ids)

    Enum.reduce(values_by_key, %{}, fn {key, contact_ids}, filtered ->
      contact_ids = Enum.filter(List.wrap(contact_ids), &MapSet.member?(allowed_contact_ids, &1))

      case contact_ids do
        [] -> filtered
        contact_ids -> Map.put(filtered, key, contact_ids)
      end
    end)
  end

  defp numeric_map(%{} = values, allowed_keys) do
    Enum.reduce(values, %{}, fn {key, value}, normalized ->
      value = numeric_value(value)

      if (allowed_keys == :all_keys or key in allowed_keys) and is_number(value) and value >= 0 do
        Map.put(normalized, key, value)
      else
        normalized
      end
    end)
  end

  defp numeric_map(_values, _allowed_keys), do: %{}

  defp numeric_map_sum(values), do: values |> Map.values() |> Enum.sum()

  defp positive_count_keys(counts),
    do: for({key, count} <- counts, positive_count?(count), do: key)

  defp positive_count?(count), do: is_integer(count) and count > 0

  defp numeric_value(value), do: ValueEncoding.numeric_value(value)

  defp positive_or_nil(count) when count > 0, do: count
  defp positive_or_nil(_count), do: nil

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_map), do: %{}

  defp list_or_empty(values) when is_list(values), do: values
  defp list_or_empty(_values), do: []

  defp non_empty([]), do: nil
  defp non_empty(map) when map == %{}, do: nil
  defp non_empty(value), do: value

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
