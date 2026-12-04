defmodule OrbitalDynamics.CandidateRefresh.SourceReports.CommandWindow do
  @moduledoc false

  # command_window_report.v1 reports: direct and result artifact reports, then
  # reports rebuilt from the command window review rows of operator review
  # packages and cadence import manifests.

  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  @keys ["source_command_window_report", "command_window_report"]
  @review {"command_window_review", "review_command_window", "source_command_window"}

  @row_defaults [
    "activity_type",
    "command_success",
    "command_result",
    "command_success_factor",
    "command_success_factor_source"
  ]

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@keys),
      result_artifact: [:artifact | @keys],
      entries: :lists,
      review: &review_report/3,
      review_build_order: :direct_first,
      report?: &report?/1
    )
  end

  defp report?(%{} = report) do
    rows = Map.get(report, "rows") || Map.get(report, :rows)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "command_window_report.v1"]
  end

  defp report?(_report), do: false

  defp review_report(kind, path, container),
    do: Collection.review_report(kind, path, container, @review, &row/1, &report/4)

  defp row(row) do
    row
    |> Collection.review_row(
      ["source_command_window"],
      [
        {"activity_id", row["activity_id"] || row["subject_id"]},
        {"timeline_id", row["timeline_id"]}
      ] ++
        Enum.map(@row_defaults, &{&1, row[&1]}) ++
        [{"activity_context", row["source_activity_context"] || row["import_activity_context"]}]
    )
    |> then(&if(OperationalFeedback.command_window_feedback_key(&1) not in [nil, ""], do: &1))
  end

  defp report(path, source, rows, container) do
    report =
      Collection.with_review_provenance(
        %{
          "schema_contract" => "command_window_report.v1",
          "source" => source,
          "rows" => rows,
          "window_count" => length(rows),
          "required_operator_action_counts" =>
            Collection.count_values(rows, "required_operator_action")
        },
        container
      )

    {path, report}
  end
end
