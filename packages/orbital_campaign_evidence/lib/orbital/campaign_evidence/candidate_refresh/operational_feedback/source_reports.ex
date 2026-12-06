defmodule Orbital.CampaignEvidence.CandidateRefresh.OperationalFeedback.SourceReports do
  @moduledoc false

  alias Orbital.CampaignEvidence.Families.Collect

  @families %{
    source_operational_timeline_reports: :operational_timeline,
    source_timeline_feedback_reports: :timeline_feedback,
    source_timeline_diff_reports: :timeline_diff,
    source_command_window_reports: :command_window,
    source_maneuver_review_reports: :maneuver_review,
    source_resource_projection_reports: :resource_projection,
    source_resource_filter_reports: :resource_filter,
    source_link_capacity_reports: :link_capacity,
    source_contact_filter_reports: :contact_filter
  }

  def reports(refresh, source_key),
    do: Collect.refresh_reports(Map.fetch!(@families, source_key), refresh)
end
