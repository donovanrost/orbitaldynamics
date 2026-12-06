defmodule Orbital.Review.OperatorReview.CandidateRejection do
  @moduledoc false

  alias Orbital.Review.Families.Support.CandidateRefreshWalk

  import Orbital.Review.Families.Support.RowSupport,
    only: [build_package: 4, compact_map: 1, review_id: 1, stringify_keys: 1]

  def report_package(report) do
    {rows, source_artifact_id, provenance} = report_package_input(report)

    build_package(rows, "candidate_rejection_report.v2", source_artifact_id, provenance)
  end

  def report_package_input(report) do
    report = stringify_keys(report || %{})

    {
      report_rows(report, "candidate_rejection_report"),
      Map.get(report, "id") || Map.get(report, "source") || "candidate_rejection_report",
      Map.get(report, "provenance", %{})
    }
  end

  def rows(rows, source) do
    rows
    |> List.wrap()
    |> Enum.map(&stringify_keys/1)
    |> Enum.filter(&review_row?/1)
    |> Enum.with_index(1)
    |> Enum.map(fn {row, index} ->
      candidate_id = row["candidate_id"] || row["activity_id"] || "candidate_rejection:#{index}"
      action = row["required_operator_action"] || "review_candidate_rejection"
      reason = row["primary_rejection_reason"] || "candidate_rejected"

      %{
        "id" => review_id(["candidate_rejection_review", candidate_id, index]),
        "review_type" => "candidate_rejection_review",
        "source" => source,
        "subject_id" => candidate_id,
        "candidate_id" => candidate_id,
        "activity_id" => row["activity_id"] || candidate_id,
        "timeline_id" => row["timeline_id"],
        "activity_type" => row["activity_type"],
        "operational_kind" => row["operational_kind"],
        "source_window_id" => row["source_window_id"],
        "source_window_type" => row["source_window_type"],
        "action" => action,
        "required_operator_action" => action,
        "approval_status" => "operator_review_required",
        "reason" => "candidate rejection requires review: #{reason}",
        "candidate_rejection_status" => row["rejection_status"],
        "candidate_rejection_reasons" => row["rejection_reasons"],
        "primary_rejection_reason" => row["primary_rejection_reason"],
        "candidate_rejection_reason_count" => row["reason_count"],
        "reviewable" => row["reviewable"],
        "violated_constraint" => row["violated_constraint"],
        "required_margin" => row["required_margin"],
        "actual_margin" => row["actual_margin"],
        "activity_context" => row["activity_context"],
        "source_candidate_rejection" => row
      }
      |> compact_map()
    end)
  end

  defp review_row?(row) do
    row["rejection_status"] == "rejected" and row["reviewable"] == true
  end

  def report_rows(report, source) do
    report = stringify_keys(report || %{})

    report
    |> Map.get("rows", [])
    |> rows(source <> ".rows")
  end

  @walk %{
    stringify: false,
    direct: [["source_candidate_rejection_report"], ["candidate_rejection_report"]],
    result_contract: "candidate_rejection_report.v2",
    result_keys: [["source_candidate_rejection_report"], ["candidate_rejection_report"]]
  }

  def candidate_refresh_rows(artifact),
    do: CandidateRefreshWalk.rows(artifact, @walk, &source_report_rows/2)

  def source_report_rows(reports, source) when is_list(reports) do
    reports
    |> Enum.with_index()
    |> Enum.flat_map(fn {report, index} ->
      source_report_rows(report, "#{source}[#{index}]")
    end)
  end

  def source_report_rows(%{} = report, source),
    do: report_rows(report, source)

  def source_report_rows(_report, _source), do: []
end
