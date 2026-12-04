defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.TimelineLifecycleState do
  @moduledoc false
  # Summarizes the `timeline_lifecycle_state_summary.v1` inputs of a candidate
  # refresh.

  alias __MODULE__.Report

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      count_source_report_values: 1,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      numeric_report_count: 2,
      sorted_string_values: 1,
      source_report_trust_boundaries: 1,
      source_report_trust_boundary_status: 1,
      sum_report_count: 2
    ]

  @counts [
    "row_count",
    "planned_activity_count",
    "realized_activity_count",
    "recordable_count",
    "preserved_count",
    "review_required_count",
    "duplicate_timeline_identity_count",
    "invalid_activity_input_count"
  ]

  @id_lists [
    "recordable_timeline_ids",
    "preserved_timeline_ids",
    "review_timeline_ids",
    "review_activity_ids"
  ]

  @id_maps [
    "review_timeline_ids_by_required_operator_action",
    "review_timeline_ids_by_status_transition_category",
    "review_timeline_ids_by_approval_transition_category"
  ]

  @count_maps [
    "transition_decision_counts",
    "required_operator_action_counts",
    "import_action_counts",
    "planned_status_category_counts",
    "realized_status_category_counts",
    "planned_approval_category_counts",
    "realized_approval_category_counts",
    "status_transition_category_counts",
    "approval_transition_category_counts"
  ]

  @transition_application_provenance_counts [
    {"transition_application_provenance_helper_counts", "helper"},
    {"transition_application_provenance_category_counts", "transition_category"},
    {"transition_application_provenance_operator_action_reason_counts", "operator_action_reason"}
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    summaries = Enum.map(sources, fn {_path, summary} -> Report.with_row_fields(summary) end)

    source = %{
      "paths" => Enum.map(sources, fn {path, _summary} -> path end),
      "contract" => "timeline_lifecycle_state_summary.v1",
      "count" => length(sources),
      "source_summary_model_counts" => count_report_field_values(summaries, "model"),
      "source_summary_schema_contract_counts" =>
        count_report_field_values(summaries, "schema_contract"),
      "trust_boundary_status" => source_report_trust_boundary_status(summaries),
      "trust_boundaries" => source_report_trust_boundaries(summaries)
    }

    counts =
      Map.new(@counts, fn field ->
        {field, sum_report_count(summaries, &numeric_report_count(&1, field))}
      end)

    invalid_activity_input_ids = id_list(summaries, "invalid_activity_input_ids")
    id_lists = Map.new(@id_lists, &{&1, id_list(summaries, &1)})

    id_maps =
      Map.new(@id_maps, fn field ->
        {field, summaries |> Enum.map(&Map.get(&1, field, %{})) |> merge_string_list_maps()}
      end)

    review_routing = review_routing(summaries)

    count_maps =
      Map.new(@count_maps, fn field ->
        {field, summaries |> Enum.map(&Map.get(&1, field, %{})) |> merge_count_maps()}
      end)

    source
    |> Map.merge(counts)
    |> Map.put("invalid_activity_input_ids", invalid_activity_input_ids)
    |> Map.merge(id_lists)
    |> Map.merge(id_maps)
    |> Map.put("review_routing", review_routing)
    |> Map.merge(count_maps)
    |> Map.merge(transition_application_provenance_fields(summaries))
    |> compact_map()
  end

  defp id_list(summaries, field) do
    summaries
    |> Enum.flat_map(&Map.get(&1, field, []))
    |> sorted_string_values()
  end

  # Review routes come from the summaries' action counts and timeline ids by action
  # as well as their review rows.
  defp review_routing(summaries) do
    action_counts =
      summaries
      |> Enum.map(&Map.get(&1, "required_operator_action_counts", %{}))
      |> merge_count_maps()
      |> map_or_empty()
      |> Map.delete("none")

    timeline_ids_by_action =
      summaries
      |> Enum.map(&Map.get(&1, "review_timeline_ids_by_required_operator_action", %{}))
      |> merge_string_list_maps()
      |> map_or_empty()

    rows_by_action =
      summaries
      |> Enum.flat_map(&Report.review_rows/1)
      |> Enum.group_by(&Map.get(&1, "required_operator_action"))
      |> Map.delete(nil)
      |> Map.delete("none")

    [Map.keys(action_counts), Map.keys(timeline_ids_by_action), Map.keys(rows_by_action)]
    |> List.flatten()
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Map.new(fn action ->
      rows = Map.get(rows_by_action, action, [])

      route =
        compact_map(%{
          "review_count" => Map.get(action_counts, action, length(rows)),
          "activity_ids" =>
            rows |> Enum.flat_map(&Report.activity_ids/1) |> sorted_string_values(),
          "timeline_ids" =>
            (Map.get(timeline_ids_by_action, action, []) ++ Enum.map(rows, & &1["timeline_id"]))
            |> sorted_string_values(),
          "status_transition_categories" => transition_categories(rows, "status_transition"),
          "approval_transition_categories" => transition_categories(rows, "approval_transition")
        })

      {action, route}
    end)
    |> non_empty_map()
  end

  defp transition_categories(rows, field) do
    rows
    |> Enum.map(&get_in(&1, [field, "transition_category"]))
    |> sorted_string_values()
  end

  defp transition_application_provenance_fields(summaries) do
    count =
      summaries
      |> Enum.map(&(&1 |> Report.transition_application_provenances() |> length()))
      |> Enum.sum()

    @transition_application_provenance_counts
    |> Map.new(fn {field, provenance_field} ->
      {field,
       summaries
       |> Enum.map(&provenance_value_counts(&1, provenance_field))
       |> merge_count_maps()}
    end)
    |> Map.put("transition_application_provenance_count", non_zero_count(count))
  end

  defp provenance_value_counts(summary, field) do
    summary
    |> Report.transition_application_provenances()
    |> Enum.map(&Map.get(&1, field))
    |> count_source_report_values()
  end

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_map), do: %{}

  defp non_zero_count(count) when is_integer(count) and count > 0, do: count
  defp non_zero_count(_count), do: nil

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
