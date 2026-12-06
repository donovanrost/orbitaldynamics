defmodule Orbital.CampaignEvidence.Families.TimelineFeedback.Summary.Report do
  @moduledoc false
  # Reads values out of one `timeline_feedback_report.v2`.

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [count_source_report_values: 1]

  @activity_id_paths [
    ["activity_id"],
    ["planned_activity_id"],
    ["realized_activity_id"],
    ["source_activity_id"],
    ["source_activity_context", "activity_id"],
    ["source_activity_context", "id"],
    ["realized_activity_context", "activity_id"],
    ["realized_activity_context", "planned_activity_id"],
    ["realized_activity_context", "realized_activity_id"]
  ]

  def row_count(report), do: length(Map.get(report, "rows", []))

  def field_counts(report, field),
    do: report |> rows() |> Enum.map(&Map.get(&1, field)) |> count_source_report_values()

  # Activity ids counted from the rows, or the counts a report without rows records.
  def activity_id_counts(report) do
    case Map.get(report, "rows", []) do
      [] ->
        Map.get(report, "activity_id_counts")

      _rows ->
        report
        |> rows()
        |> Enum.map(fn row ->
          @activity_id_paths
          |> Enum.map(&get_in(row, &1))
          |> Enum.map(&ValueEncoding.stable_id_or_nil/1)
          |> Enum.find(&(&1 not in [nil, ""]))
        end)
        |> count_source_report_values()
    end
  end

  defp rows(report) do
    report
    |> Map.get("rows", [])
    |> Enum.map(&EncodedValue.stringify_keys_preserving_values/1)
  end
end
