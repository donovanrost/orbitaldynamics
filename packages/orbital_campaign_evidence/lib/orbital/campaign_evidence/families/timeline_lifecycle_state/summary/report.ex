defmodule Orbital.CampaignEvidence.Families.TimelineLifecycleState.Summary.Report do
  @moduledoc false
  # Values read from one `timeline_lifecycle_state_summary.v1` input. A summary that
  # carries lifecycle rows (`rows`, or else `review_rows`) has its row-derived
  # fields recomputed from them.

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [count_source_report_values: 1, sorted_string_values: 1]

  # Row values counted by value: {summary field, row path}.
  @row_value_counts [
    {"transition_decision_counts", ["transition_decision"]},
    {"required_operator_action_counts", ["required_operator_action"]},
    {"import_action_counts", ["import_action"]},
    {"planned_status_category_counts", ["planned_status_category"]},
    {"realized_status_category_counts", ["realized_status_category"]},
    {"planned_approval_category_counts", ["planned_approval_category"]},
    {"realized_approval_category_counts", ["realized_approval_category"]},
    {"status_transition_category_counts", ["status_transition", "transition_category"]},
    {"approval_transition_category_counts", ["approval_transition", "transition_category"]}
  ]

  # Review row timeline ids grouped by: {summary field, row path}.
  @review_timeline_id_groups [
    {"review_timeline_ids_by_required_operator_action", ["required_operator_action"]},
    {"review_timeline_ids_by_status_transition_category",
     ["status_transition", "transition_category"]},
    {"review_timeline_ids_by_approval_transition_category",
     ["approval_transition", "transition_category"]}
  ]

  def with_row_fields(%{} = summary) do
    case rows(summary) do
      [] ->
        summary

      rows ->
        review_rows = review_required(rows)

        summary
        |> Map.merge(row_fields(rows))
        |> Map.merge(review_row_fields(review_rows))
    end
  end

  def with_row_fields(summary), do: summary

  def rows(%{} = summary) do
    summary
    |> map_rows("rows")
    |> case do
      [] -> map_rows(summary, "review_rows")
      rows -> rows
    end
    |> Enum.map(&EncodedValue.stringify_keys/1)
  end

  def review_rows(summary), do: summary |> rows() |> review_required()

  def activity_ids(row) do
    [
      Map.get(row, "activity_id"),
      Map.get(row, "planned_activity_id"),
      Map.get(row, "realized_activity_id")
    ] ++
      List.wrap(Map.get(row, "planned_activity_ids")) ++
      List.wrap(Map.get(row, "realized_activity_ids"))
  end

  def transition_application_provenances(%{} = summary) do
    summary
    |> rows()
    |> Enum.flat_map(fn row ->
      [
        Map.get(row, "transition_application_provenance"),
        get_in(row, ["activity_context", "transition_application_provenance"]),
        get_in(row, ["planned_activity_context", "transition_application_provenance"]),
        get_in(row, ["realized_activity_context", "transition_application_provenance"])
      ]
      |> Enum.filter(&is_map/1)
      |> Enum.uniq()
    end)
  end

  defp map_rows(summary, field) do
    summary
    |> Map.get(field, [])
    |> List.wrap()
    |> Enum.filter(&is_map/1)
  end

  defp review_required(rows) do
    rows
    |> Enum.filter(&is_map/1)
    |> Enum.filter(&(&1["review_required"] == true))
  end

  defp row_fields(rows) do
    counts = %{
      "row_count" => length(rows),
      "recordable_count" => Enum.count(rows, &(&1["transition_decision"] == "record")),
      "preserved_count" => Enum.count(rows, &(&1["transition_decision"] == "none")),
      "duplicate_timeline_identity_count" =>
        Enum.count(rows, &(&1["timeline_identity_collision"] == true))
    }

    value_counts =
      Map.new(@row_value_counts, fn {field, path} ->
        {field, rows |> Enum.map(&value_at(&1, path)) |> count_source_report_values()}
      end)

    timeline_ids = %{
      "recordable_timeline_ids" => timeline_ids(rows, &(&1["transition_decision"] == "record")),
      "preserved_timeline_ids" => timeline_ids(rows, &(&1["transition_decision"] == "none"))
    }

    invalid_rows = Enum.filter(rows, &(&1["invalid_activity_input"] == true))

    invalid_inputs = %{
      "invalid_activity_input_count" => length(invalid_rows),
      "invalid_activity_input_ids" =>
        invalid_rows |> Enum.flat_map(&activity_ids/1) |> sorted_string_values()
    }

    counts
    |> Map.merge(value_counts)
    |> Map.merge(timeline_ids)
    |> Map.merge(invalid_inputs)
  end

  defp review_row_fields(review_rows) do
    review = %{
      "review_required_count" => length(review_rows),
      "review_activity_ids" =>
        review_rows |> Enum.flat_map(&activity_ids/1) |> sorted_string_values(),
      "review_timeline_ids" => timeline_ids(review_rows, fn _row -> true end)
    }

    Map.merge(
      review,
      Map.new(@review_timeline_id_groups, fn {field, path} ->
        {field, timeline_ids_by(review_rows, &value_at(&1, path))}
      end)
    )
  end

  defp timeline_ids(rows, predicate) do
    rows
    |> Enum.filter(predicate)
    |> Enum.map(&Map.get(&1, "timeline_id"))
    |> sorted_string_values()
  end

  defp timeline_ids_by(rows, classifier) do
    rows
    |> Enum.group_by(classifier)
    |> Enum.reject(fn {key, _rows} -> key in [nil, ""] end)
    |> Map.new(fn {key, grouped_rows} ->
      {to_string(key), timeline_ids(grouped_rows, fn _row -> true end)}
    end)
    |> case do
      map when map_size(map) == 0 -> nil
      map -> map
    end
  end

  defp value_at(map, [field]), do: Map.get(map, field)
  defp value_at(map, path), do: get_in(map, path)
end
