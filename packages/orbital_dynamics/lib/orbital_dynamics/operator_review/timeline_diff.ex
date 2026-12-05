defmodule OrbitalDynamics.OperatorReview.TimelineDiff do
  @moduledoc false

  alias Orbital.Lineage.Rows
  alias OrbitalDynamics.CampaignEvidence.Families.TimelineDiff.ReviewRows, as: FamilyReviewRows

  import OrbitalDynamics.OperatorReview.RowSupport,
    only: [build_package: 4, compact_map: 1, stringify_keys: 1]

  def report_package(report) do
    {rows, source_artifact_id, provenance} = report_package_input(report)

    build_package(rows, "timeline_diff_report.v1", source_artifact_id, provenance)
  end

  def summary_package(summary) do
    {rows, source_artifact_id, provenance} = summary_package_input(summary)

    build_package(rows, "timeline_diff_summary.v1", source_artifact_id, provenance)
  end

  def report_package_input(report) do
    report = stringify_keys(report || %{})

    {
      rows(Map.get(report, "rows", [])),
      Map.get(report, "id") || Map.get(report, "source") || "timeline_diff_report",
      Map.get(report, "provenance", %{})
    }
  end

  def summary_package_input(summary) do
    summary = stringify_keys(summary || %{})
    summary = Map.put_new(summary, "schema_contract", "timeline_diff_summary.v1")

    {
      summary_rows(summary),
      Map.get(summary, "id") || Map.get(summary, "source") || "timeline_diff_summary",
      Map.get(summary, "provenance", %{})
    }
  end

  def candidate_refresh_rows(artifact) do
    direct_rows =
      [
        {"candidate_refresh.accepted_planning_state.source_timeline_diff_report",
         get_in(artifact, ["accepted_planning_state", "source_timeline_diff_report"])},
        {"candidate_refresh.accepted_planning_state.timeline_diff_report",
         get_in(artifact, ["accepted_planning_state", "timeline_diff_report"])},
        {"candidate_refresh.mission_state.source_timeline_diff_report",
         get_in(artifact, ["mission_state", "source_timeline_diff_report"])},
        {"candidate_refresh.mission_state.timeline_diff_report",
         get_in(artifact, ["mission_state", "timeline_diff_report"])},
        {"candidate_refresh.source_timeline_diff_report",
         artifact["source_timeline_diff_report"]},
        {"candidate_refresh.timeline_diff_report", artifact["timeline_diff_report"]}
      ]
      |> Enum.flat_map(fn {source, report_or_reports} ->
        source_report_rows(report_or_reports, source)
      end)

    summary_rows =
      [
        {"candidate_refresh.accepted_planning_state.source_timeline_diff_summary",
         get_in(artifact, ["accepted_planning_state", "source_timeline_diff_summary"])},
        {"candidate_refresh.accepted_planning_state.timeline_diff_summary",
         get_in(artifact, ["accepted_planning_state", "timeline_diff_summary"])},
        {"candidate_refresh.mission_state.source_timeline_diff_summary",
         get_in(artifact, ["mission_state", "source_timeline_diff_summary"])},
        {"candidate_refresh.mission_state.timeline_diff_summary",
         get_in(artifact, ["mission_state", "timeline_diff_summary"])},
        {"candidate_refresh.source_timeline_diff_summary",
         artifact["source_timeline_diff_summary"]},
        {"candidate_refresh.timeline_diff_summary", artifact["timeline_diff_summary"]}
      ]
      |> Enum.flat_map(fn {source, summary_or_summaries} ->
        source_summary_rows(summary_or_summaries, source)
      end)

    direct_rows ++ summary_rows ++ candidate_refresh_result_artifact_rows(artifact)
  end

  defp source_report_rows(reports, source) when is_list(reports) do
    reports
    |> Enum.with_index()
    |> Enum.flat_map(fn {report, index} ->
      source_report_rows(report, "#{source}[#{index}]")
    end)
  end

  defp source_report_rows(%{} = report, source) do
    report
    |> stringify_keys()
    |> Map.get("rows", [])
    |> rows("#{source}.rows")
  end

  defp source_report_rows(_report, _source), do: []

  defp source_summary_rows(summaries, source) when is_list(summaries) do
    summaries
    |> Enum.with_index()
    |> Enum.flat_map(fn {summary, index} ->
      source_summary_rows(summary, "#{source}[#{index}]")
    end)
  end

  defp source_summary_rows(%{} = summary, source) do
    summary
    |> stringify_keys()
    |> summary_rows("#{source}.review_rows")
  end

  defp source_summary_rows(_summary, _source), do: []

  defp candidate_refresh_result_artifact_rows(artifact) do
    [
      {"candidate_refresh.source_result_artifact", artifact["source_result_artifact"]},
      {"candidate_refresh.result_artifact", artifact["result_artifact"]}
    ]
    |> Enum.flat_map(fn {source, artifact_or_artifacts} ->
      result_artifact_rows(artifact_or_artifacts, source)
    end)
  end

  defp result_artifact_rows(artifacts, source) when is_list(artifacts) do
    artifacts
    |> Enum.with_index()
    |> Enum.flat_map(fn {artifact, index} ->
      result_artifact_rows(artifact, "#{source}[#{index}]")
    end)
  end

  defp result_artifact_rows(
         %{"schema_contract" => "timeline_diff_report.v1"} = report,
         source
       ) do
    source_report_rows(report, source)
  end

  defp result_artifact_rows(
         %{"schema_contract" => "timeline_diff_summary.v1"} = summary,
         source
       ) do
    source_summary_rows(summary, source)
  end

  defp result_artifact_rows(%{} = artifact, source) do
    artifact = stringify_keys(artifact)

    [
      {"#{source}.source_timeline_diff_report", artifact["source_timeline_diff_report"]},
      {"#{source}.timeline_diff_report", artifact["timeline_diff_report"]},
      {"#{source}.source_timeline_diff_summary", artifact["source_timeline_diff_summary"]},
      {"#{source}.timeline_diff_summary", artifact["timeline_diff_summary"]}
    ]
    |> Enum.flat_map(fn
      {summary_source, %{} = summary_or_report} ->
        summary_or_report = stringify_keys(summary_or_report)

        case summary_or_report["schema_contract"] do
          "timeline_diff_summary.v1" ->
            source_summary_rows(summary_or_report, summary_source)

          _contract ->
            source_report_rows(summary_or_report, summary_source)
        end

      {summary_source, summaries_or_reports} ->
        source_report_rows(summaries_or_reports, summary_source) ++
          source_summary_rows(summaries_or_reports, summary_source)
    end)
  end

  defp result_artifact_rows(_artifact, _source), do: []

  def rows(rows, source \\ "timeline_diff_report.rows") do
    rows
    |> Enum.map(&stringify_keys/1)
    |> Enum.filter(&Map.get(&1, "requires_operator_review", false))
    |> Enum.with_index(1)
    |> Enum.map(fn {row, index} ->
      review_row(row, index, source)
    end)
  end

  def summary_rows(summary, source \\ "timeline_diff_summary.review_rows")

  def summary_rows(%{} = summary, source) do
    summary
    |> Map.get("review_rows", [])
    |> rows(source)
    |> Enum.map(&put_summary_context(&1, summary))
  end

  def put_summary_context(row, summary) do
    %{
      "source_artifact_type" => summary["source_artifact_type"],
      "source_timeline_diff_summary_source_activity_count" => summary["source_activity_count"],
      "source_timeline_diff_summary_replacement_activity_count" =>
        summary["replacement_activity_count"],
      "source_timeline_diff_summary_row_count" => summary["row_count"],
      "source_timeline_diff_summary_added_count" => summary["added_count"],
      "source_timeline_diff_summary_removed_count" => summary["removed_count"],
      "source_timeline_diff_summary_changed_count" => summary["changed_count"],
      "source_timeline_diff_summary_unchanged_count" => summary["unchanged_count"],
      "source_timeline_diff_summary_review_required_count" => summary["review_required_count"],
      "source_timeline_diff_summary_duplicate_timeline_identity_count" =>
        summary["duplicate_timeline_identity_count"],
      "source_timeline_diff_summary_invalid_source_activity_input_count" =>
        summary["invalid_source_activity_input_count"],
      "source_timeline_diff_summary_invalid_replacement_activity_input_count" =>
        summary["invalid_replacement_activity_input_count"],
      "source_timeline_diff_summary_diff_status_counts" => summary["diff_status_counts"],
      "source_timeline_diff_summary_transition_decision_counts" =>
        summary["transition_decision_counts"],
      "source_timeline_diff_summary_required_operator_action_counts" =>
        summary["required_operator_action_counts"],
      "source_timeline_diff_summary_changed_field_counts" => summary["changed_field_counts"],
      "source_timeline_diff_summary_status_transition_category_counts" =>
        summary["status_transition_category_counts"],
      "source_timeline_diff_summary_approval_transition_category_counts" =>
        summary["approval_transition_category_counts"],
      "source_timeline_diff_summary_added_timeline_ids" => summary["added_timeline_ids"],
      "source_timeline_diff_summary_removed_timeline_ids" => summary["removed_timeline_ids"],
      "source_timeline_diff_summary_changed_timeline_ids" => summary["changed_timeline_ids"],
      "source_timeline_diff_summary_unchanged_timeline_ids" => summary["unchanged_timeline_ids"],
      "source_timeline_diff_summary_duplicate_timeline_identity_ids" =>
        summary["duplicate_timeline_identity_ids"],
      "source_timeline_diff_summary_invalid_source_activity_input_ids" =>
        summary["invalid_source_activity_input_ids"],
      "source_timeline_diff_summary_invalid_replacement_activity_input_ids" =>
        summary["invalid_replacement_activity_input_ids"],
      "source_timeline_diff_summary_review_timeline_ids" => summary["review_timeline_ids"],
      "source_timeline_diff_summary_review_timeline_ids_by_required_operator_action" =>
        summary["review_timeline_ids_by_required_operator_action"],
      "source_timeline_diff_summary_review_timeline_ids_by_status_transition_category" =>
        summary["review_timeline_ids_by_status_transition_category"],
      "source_timeline_diff_summary_review_timeline_ids_by_approval_transition_category" =>
        summary["review_timeline_ids_by_approval_transition_category"],
      "source_timeline_diff_summary_timeline_ids_by_changed_field" =>
        summary["timeline_ids_by_changed_field"],
      "source_timeline_diff_summary" => summary
    }
    |> compact_map()
    |> then(&Map.merge(row, &1))
  end

  def review_row(row, index, source) do
    Rows.build(FamilyReviewRows.spec(), row, %{source: source, index: index, bound: %{}})
  end
end
