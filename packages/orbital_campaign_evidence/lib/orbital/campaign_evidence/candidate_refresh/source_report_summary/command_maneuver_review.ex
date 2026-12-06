defmodule Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.CommandManeuverReview do
  @moduledoc false
  # Describes one `command_window_report.v2` / `maneuver_review_report.v2` report as an
  # operational feedback source. The summaries are `Families.CommandWindow.Summary` and
  # `Families.ManeuverReview.Summary`.

  alias Orbital.CampaignEvidence.Families.CommandWindow.Summary.Report
  alias Orbital.CampaignEvidence.CandidateRefresh.OperationalFeedback

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1]

  def command_window_report_source(%{} = report) do
    rows = Map.get(report, "rows", [])
    trust_boundaries = OperationalFeedback.source_command_window_trust_boundaries([report])

    %{
      "source" => "command_window_report.rows",
      "source_report_contract" => Map.get(report, "schema_contract", "command_window_report.v2"),
      "source_report_count" => 1,
      "source_report_row_count" => length(rows),
      "source_command_feedback_count" => Report.command_feedback_count(report),
      "input_keys" =>
        Report.input_keys([report], &OperationalFeedback.command_window_report_feedback/1),
      "trust_boundary_status" => trust_boundary_status(trust_boundaries),
      "trust_boundaries" => trust_boundaries,
      "source_required_operator_action_counts" => Report.required_operator_action_counts(report)
    }
    |> compact_map()
  end

  def maneuver_review_report_source(%{} = report) do
    rows = Map.get(report, "rows", [])
    trust_boundaries = OperationalFeedback.source_maneuver_review_trust_boundaries([report])

    %{
      "source" => "maneuver_review_report.rows",
      "source_report_contract" => Map.get(report, "schema_contract", "maneuver_review_report.v2"),
      "source_report_count" => 1,
      "source_report_row_count" => length(rows),
      "source_maneuver_success_feedback_count" => Report.maneuver_success_feedback_count(report),
      "source_execution_uncertainty_declared_count" =>
        Report.execution_uncertainty_count(report, "declared"),
      "source_execution_uncertainty_missing_count" =>
        Report.execution_uncertainty_count(report, "missing"),
      "input_keys" =>
        Report.input_keys([report], &OperationalFeedback.maneuver_review_report_feedback/1),
      "trust_boundary_status" => trust_boundary_status(trust_boundaries),
      "trust_boundaries" => trust_boundaries,
      "source_required_operator_action_counts" => Report.required_operator_action_counts(report)
    }
    |> compact_map()
  end

  defp trust_boundary_status([]), do: "missing"
  defp trust_boundary_status(_trust_boundaries), do: "declared"
end
