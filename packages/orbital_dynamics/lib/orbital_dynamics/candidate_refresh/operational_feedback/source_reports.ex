defmodule OrbitalDynamics.CandidateRefresh.OperationalFeedback.SourceReports do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ResultArtifactTrustBoundary

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactFilter,
    as: ContactFilterSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.LinkCapacity,
    as: LinkCapacitySourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.CommandWindow,
    as: CommandWindowSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ManeuverReview,
    as: ManeuverReviewSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.OperationalTimeline,
    as: OperationalTimelineSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Resource,
    as: ResourceSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineDiff,
    as: TimelineDiffSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineFeedback,
    as: TimelineFeedbackSourceReports

  def reports(refresh, :source_operational_timeline_reports) do
    inherited_result_artifact_source_reports(
      refresh,
      &OperationalTimelineSourceReports.reports/2
    )
  end

  def reports(refresh, :source_timeline_feedback_reports) do
    TimelineFeedbackSourceReports.reports(refresh)
  end

  def reports(refresh, :source_timeline_diff_reports) do
    inherited_result_artifact_source_reports(
      refresh,
      &TimelineDiffSourceReports.reports/2
    )
  end

  def reports(refresh, :source_command_window_reports) do
    inherited_result_artifact_source_reports(
      refresh,
      &CommandWindowSourceReports.reports/2
    )
  end

  def reports(refresh, :source_maneuver_review_reports) do
    inherited_result_artifact_source_reports(
      refresh,
      &ManeuverReviewSourceReports.reports/2
    )
  end

  def reports(refresh, :source_resource_projection_reports) do
    inherited_result_artifact_source_reports(
      refresh,
      &ResourceSourceReports.resource_projection_reports/2
    )
  end

  def reports(refresh, :source_resource_filter_reports) do
    inherited_result_artifact_source_reports(
      refresh,
      &ResourceSourceReports.resource_filter_reports/2
    )
  end

  def reports(refresh, :source_link_capacity_reports) do
    inherited_result_artifact_source_reports(
      refresh,
      &LinkCapacitySourceReports.reports/2
    )
  end

  def reports(refresh, :source_contact_filter_reports) do
    inherited_result_artifact_source_reports(
      refresh,
      &ContactFilterSourceReports.reports/2
    )
  end

  defp inherited_result_artifact_source_reports(refresh, reports_fun) do
    reports_fun.(
      refresh,
      &ResultArtifactTrustBoundary.inherit/2
    )
  end
end
