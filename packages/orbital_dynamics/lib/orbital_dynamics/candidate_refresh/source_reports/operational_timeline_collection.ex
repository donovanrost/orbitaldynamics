defmodule OrbitalDynamics.CandidateRefresh.SourceReports.OperationalTimelineCollection do
  @moduledoc false

  # operational_timeline_report.v1 reports: direct reports (mission state
  # copies of root reports dropped), result artifacts themselves and their
  # nested reports, then reports rebuilt from the operational timeline review
  # rows of operator review packages and cadence import manifests. Artifacts
  # and collected reports keep keyword lists as lists.

  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  @report_keys ["source_operational_timeline_report", "operational_timeline_report"]

  @review {"operational_timeline_review", "review_operational_timeline",
           "source_operational_timeline"}

  @row_defaults [
    "activity_type",
    "operational_kind",
    "direction",
    "ground_station_id",
    "target_id",
    "contact_success_factor",
    "command_success_factor",
    "maneuver_success_factor",
    "observation_success_factor",
    "throughput_completion_fraction"
  ]

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@report_keys),
      mission_state_copies: :drop,
      result_artifact: [:artifact_as_is | @report_keys],
      entries: :lists,
      review: &review_report/3,
      review_build_order: :direct_first,
      keyword_lists: :lists,
      report?: &report?/1
    )
  end

  defp report?(%{} = report) do
    rows = Map.get(report, "rows") || Map.get(report, :rows)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "operational_timeline_report.v1"]
  end

  defp report?(_report), do: false

  defp review_report(kind, path, container),
    do: Collection.review_report(kind, path, container, @review, &row/1, &report/4)

  defp row(row) do
    row
    |> Collection.review_row(
      ["source_operational_timeline"],
      [
        {"activity_id", row["activity_id"] || row["subject_id"]},
        {"timeline_id", row["timeline_id"] || row["subject_id"]}
      ] ++
        Enum.map(@row_defaults, &{&1, row[&1]}) ++
        [{"activity_context", row["source_activity_context"] || row["import_activity_context"]}]
    )
    |> then(
      &if(OperationalFeedback.operational_timeline_feedback_key(&1) not in [nil, ""], do: &1)
    )
  end

  defp report(path, source, rows, container) do
    report =
      Collection.with_review_provenance(
        %{
          "schema_contract" => "operational_timeline_report.v1",
          "model" => "preserved_operational_timeline_rows",
          "source" => source,
          "rows" => rows,
          "row_count" => length(rows),
          "contact_count" =>
            Enum.count(rows, &OperationalFeedback.operational_timeline_contact_feedback_row?/1),
          "command_count" =>
            Enum.count(rows, &OperationalFeedback.operational_timeline_command_feedback_row?/1),
          "maneuver_count" =>
            Enum.count(rows, &OperationalFeedback.operational_timeline_maneuver_feedback_row?/1),
          "observation_count" =>
            Enum.count(
              rows,
              &OperationalFeedback.operational_timeline_observation_feedback_row?/1
            ),
          "required_operator_action_counts" =>
            Collection.count_values(rows, "required_operator_action")
        },
        container
      )

    {path, report}
  end
end
