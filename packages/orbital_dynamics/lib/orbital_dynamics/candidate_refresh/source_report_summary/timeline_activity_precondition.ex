defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.TimelineActivityPrecondition do
  @moduledoc false
  # Summarizes the `timeline_activity_precondition_summary.v1` inputs of a candidate
  # refresh. Precondition counts, statuses and types come from a summary's
  # precondition rows (`preconditions`, or those of its `rows`) when it has any,
  # and from its own fields otherwise.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      count_source_report_values: 1,
      merge_count_maps: 1,
      numeric_report_count: 2,
      sorted_string_values: 1,
      source_report_trust_boundaries: 1,
      source_report_trust_boundary_status: 1,
      sum_report_count: 2
    ]

  # Precondition statuses counted: {summary count field, row status}.
  @status_counts [
    {"blocked_precondition_count", "blocked"},
    {"review_precondition_count", "review_required"}
  ]

  # Precondition types by status: {summary field, summary types field, row status}.
  @type_counts [
    {"blocked_precondition_type_counts", "blocked_precondition_types", "blocked"},
    {"review_precondition_type_counts", "review_precondition_types", "review_required"}
  ]

  # Identifier lists counted by value: {summary field, summary list field}.
  @id_list_counts [
    {"dependency_activity_id_counts", "dependency_activity_ids"},
    {"dependency_timeline_id_counts", "dependency_timeline_ids"},
    {"exclusive_with_activity_id_counts", "exclusive_with_activity_ids"},
    {"exclusive_with_timeline_id_counts", "exclusive_with_timeline_ids"},
    {"duplicate_dependency_activity_id_counts", "duplicate_dependency_activity_ids"},
    {"duplicate_dependency_timeline_id_counts", "duplicate_dependency_timeline_ids"},
    {"duplicate_exclusivity_activity_id_counts", "duplicate_exclusivity_activity_ids"},
    {"duplicate_exclusivity_timeline_id_counts", "duplicate_exclusivity_timeline_ids"}
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    summaries = Enum.map(sources, fn {_path, summary} -> summary end)

    source = %{
      "paths" => Enum.map(sources, fn {path, _summary} -> path end),
      "contract" => contract(summaries),
      "count" => length(sources),
      "source_summary_model_counts" => count_report_field_values(summaries, "model"),
      "source_summary_schema_contract_counts" =>
        count_report_field_values(summaries, "schema_contract"),
      "trust_boundary_status" => source_report_trust_boundary_status(summaries),
      "trust_boundaries" => source_report_trust_boundaries(summaries)
    }

    row_count = sum_report_count(summaries, &row_count/1)

    status_counts =
      Map.new(@status_counts, fn {field, status} ->
        {field, sum_report_count(summaries, &precondition_count(&1, field, status))}
      end)

    precondition_status_counts =
      merge_summary_counts(summaries, &(&1 |> precondition_status() |> List.wrap()))

    type_counts =
      Map.new(@type_counts, fn {field, types_field, status} ->
        {field,
         merge_summary_counts(
           summaries,
           &(&1 |> precondition_types(types_field, status) |> List.wrap())
         )}
      end)

    input_issues = %{
      "invalid_activity_input_count" => sum_report_count(summaries, &invalid_input_count/1),
      "invalid_activity_input_reasons" =>
        summaries |> Enum.flat_map(&invalid_input_reasons/1) |> sorted_string_values(),
      "invalid_activity_input_reason_counts" =>
        merge_summary_counts(summaries, &invalid_input_reasons/1),
      "allow_overlap_counts" => merge_summary_counts(summaries, &allow_overlap/1)
    }

    identities = %{
      "activity_id_counts" =>
        merge_summary_counts(summaries, &identity_values(&1, "activity_id")),
      "timeline_id_counts" => merge_summary_counts(summaries, &identity_values(&1, "timeline_id"))
    }

    id_list_counts =
      Map.new(@id_list_counts, fn {field, list_field} ->
        {field, merge_summary_counts(summaries, &(&1 |> Map.get(list_field) |> List.wrap()))}
      end)

    source
    |> Map.put("row_count", row_count)
    |> Map.merge(status_counts)
    |> Map.put("precondition_status_counts", precondition_status_counts)
    |> Map.merge(type_counts)
    |> Map.merge(input_issues)
    |> Map.merge(identities)
    |> Map.merge(id_list_counts)
    |> compact_map()
  end

  defp contract(summaries) do
    summaries
    |> Enum.map(&Map.get(&1, "schema_contract"))
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      [] -> nil
      _contracts -> "timeline_activity_precondition_summary.v1"
    end
  end

  # Counts each summary's values, then merges the per-summary counts.
  defp merge_summary_counts(summaries, summary_values) do
    summaries
    |> Enum.map(&(&1 |> summary_values.() |> count_source_report_values()))
    |> merge_count_maps()
  end

  defp row_count(%{"preconditions" => preconditions}) when is_list(preconditions),
    do: length(preconditions)

  defp row_count(_summary), do: 0

  defp precondition_rows(%{"preconditions" => rows}) when is_list(rows), do: map_rows(rows)

  defp precondition_rows(%{"rows" => rows}) when is_list(rows) do
    rows
    |> Enum.flat_map(fn
      %{} = row -> List.wrap(Map.get(row, "preconditions"))
      _row -> []
    end)
    |> map_rows()
  end

  defp precondition_rows(_summary), do: []

  defp map_rows(rows) do
    rows
    |> Enum.filter(&is_map/1)
    |> Enum.map(&EncodedValue.stringify_keys/1)
  end

  defp precondition_count(summary, count_field, status) do
    case precondition_rows(summary) do
      [] -> numeric_report_count(summary, count_field)
      rows -> Enum.count(rows, &status?(&1, status))
    end
  end

  defp precondition_status(summary) do
    case precondition_rows(summary) do
      [] ->
        Map.get(summary, "precondition_status")

      rows ->
        cond do
          Enum.any?(rows, &status?(&1, "blocked")) -> "blocked"
          Enum.any?(rows, &status?(&1, "review_required")) -> "review_required"
          true -> "clear"
        end
    end
  end

  defp precondition_types(summary, types_field, status) do
    case precondition_rows(summary) do
      [] ->
        Map.get(summary, types_field, [])

      rows ->
        rows
        |> Enum.filter(&status?(&1, status))
        |> Enum.map(&Map.get(&1, "type"))
        |> sorted_string_values()
    end
  end

  defp status?(row, status), do: row["status"] == status

  defp invalid_input_count(summary) do
    case numeric_report_count(summary, "invalid_activity_input_count") do
      0 -> if Map.get(summary, "invalid_activity_input") == true, do: 1, else: 0
      count -> count
    end
  end

  defp invalid_input_reasons(summary) do
    (List.wrap(Map.get(summary, "invalid_activity_input_reasons")) ++
       List.wrap(Map.get(summary, "invalid_activity_input_reason")))
    |> sorted_string_values()
  end

  defp allow_overlap(summary) do
    case Map.get(summary, "allow_overlap") do
      value when is_boolean(value) -> [to_string(value)]
      value when is_binary(value) and value != "" -> [value]
      _value -> []
    end
  end

  defp identity_values(summary, field) do
    [Map.get(summary, field), get_in(summary, ["timeline_identity", field])]
  end
end
