defmodule Orbital.CampaignEvidence.CandidateRefresh.OperationalFeedback.TimelineReportSources do
  @moduledoc false

  alias Orbital.CampaignEvidence.Feedback.TrustBoundaries
  alias Orbital.CampaignEvidence.CandidateRefresh.OperationalFeedback
  alias Orbital.Timeline.Feedback, as: TimelineFeedback

  def operational_timeline_feedback(reports) when is_list(reports) do
    reports
    |> OperationalFeedback.source_report_feedback(
      &OperationalFeedback.operational_timeline_report_feedback/1
    )
    |> TrustBoundaries.put_single(reports, :operational_timeline)
    |> OperationalFeedback.compact()
  end

  def operational_timeline_feedback(_reports), do: %{}

  def timeline_feedback(reports) when is_list(reports) do
    reports
    |> OperationalFeedback.source_report_feedback(&TimelineFeedback.operational_feedback/1)
    |> TrustBoundaries.put_single(reports, :timeline_feedback)
    |> OperationalFeedback.compact()
  end

  def timeline_feedback(_reports), do: %{}

  def timeline_diff_feedback(reports) when is_list(reports) do
    reports
    |> OperationalFeedback.source_report_feedback(
      &OperationalFeedback.timeline_diff_report_feedback/1
    )
    |> TrustBoundaries.put_single(reports, :timeline_diff)
    |> OperationalFeedback.compact()
  end

  def timeline_diff_feedback(_reports), do: %{}

  def command_window_feedback(reports) when is_list(reports) do
    reports
    |> OperationalFeedback.source_report_feedback(
      &OperationalFeedback.command_window_report_feedback/1
    )
    |> TrustBoundaries.put_single(reports, :command_window)
    |> OperationalFeedback.compact()
  end

  def command_window_feedback(_reports), do: %{}

  def maneuver_review_feedback(reports) when is_list(reports) do
    reports
    |> OperationalFeedback.source_report_feedback(
      &OperationalFeedback.maneuver_review_report_feedback/1
    )
    |> TrustBoundaries.put_single(reports, :maneuver_review)
    |> OperationalFeedback.compact()
  end

  def maneuver_review_feedback(_reports), do: %{}
end
