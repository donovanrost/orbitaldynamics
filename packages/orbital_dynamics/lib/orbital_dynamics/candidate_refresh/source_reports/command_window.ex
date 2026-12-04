defmodule OrbitalDynamics.CandidateRefresh.SourceReports.CommandWindow do
  @moduledoc false

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection

  @review_types {"command_window_review", "review_command_window"}

  @row_defaults [
    "activity_type",
    "command_success",
    "command_result",
    "command_success_factor",
    "command_success_factor_source"
  ]

  def entries(path, value) do
    TimelineCollection.entries(path, value, &stringify_keys/1, &report?/1)
  end

  def review_entries(path, value, kind) do
    EntryFallbacks.entries(path, value, fn entry_path, entry_value ->
      review_report(entry_path, stringify_keys(entry_value), kind)
    end)
  end

  def report?(%{} = report) do
    rows = Map.get(report, "rows") || Map.get(report, :rows)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "command_window_report.v1"]
  end

  def report?(_report), do: false

  defp review_report(path, %{} = artifact, kind) do
    TimelineCollection.rows_report(
      "#{path}.rows.source_command_window",
      "#{kind}.rows.source_command_window",
      TimelineCollection.review_rows(
        artifact,
        kind,
        @review_types,
        &stringify_keys/1,
        &row_from_review_or_import_row/1
      ),
      artifact,
      &review_report_fields/2,
      &stringify_keys/1
    )
  end

  defp review_report_fields(source, rows) do
    %{
      "schema_contract" => "command_window_report.v1",
      "source" => source,
      "rows" => rows,
      "window_count" => length(rows),
      "required_operator_action_counts" =>
        TimelineCollection.count_rows(rows, "required_operator_action")
    }
  end

  defp row_from_review_or_import_row(%{} = row) do
    row
    |> Map.drop(["source_review_row"])
    |> Map.merge(embedded_command_window(row))
    |> Map.put_new("activity_id", row["activity_id"] || row["subject_id"])
    |> Map.put_new("timeline_id", row["timeline_id"])
    |> put_row_defaults(row)
    |> Map.put_new(
      "activity_context",
      row["source_activity_context"] || row["import_activity_context"]
    )
    |> compact_map()
    |> command_window_feedback_row()
  end

  defp embedded_command_window(row) do
    cond do
      is_map(row["source_command_window"]) ->
        row["source_command_window"]

      is_map(get_in(row, ["source_review_row", "source_command_window"])) ->
        get_in(row, ["source_review_row", "source_command_window"])

      true ->
        %{}
    end
    |> case do
      %{} = command_window -> stringify_keys(command_window)
      _command_window -> %{}
    end
  end

  defp put_row_defaults(row, source_row) do
    Enum.reduce(@row_defaults, row, fn field, row ->
      Map.put_new(row, field, source_row[field])
    end)
  end

  defp command_window_feedback_row(%{} = command_window_row) do
    if OperationalFeedback.command_window_feedback_key(command_window_row) not in [nil, ""] do
      command_window_row
    end
  end

  defp command_window_feedback_row(_command_window_row), do: nil

  defp stringify_keys(value), do: TimelineCollection.stringify_keys_preserving_lists(value)
end
