defmodule OrbitalDynamics.CampaignPlanner.ReviewSourceReports do
  @moduledoc false

  # Command window, maneuver review, operational timeline and timeline
  # feedback reports. Result artifacts and prior plan reports are read from
  # the mission state or prior plan as given (a nil one raises, atom keys
  # are not found).

  alias __MODULE__.SourceMetadata
  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def command_window_reports(mission_state),
    do: SourceEntries.mission_state(:command_window, mission_state)

  def maneuver_review_reports(mission_state),
    do: SourceEntries.mission_state(:maneuver_review, mission_state)

  def operational_timeline_reports(mission_state),
    do: SourceEntries.mission_state(:operational_timeline, mission_state)

  def timeline_feedback_reports(mission_state),
    do: SourceEntries.mission_state(:timeline_feedback, mission_state)

  def prior_plan_command_window_reports(prior_plan),
    do: SourceEntries.prior_plan(:command_window, prior_plan)

  def prior_plan_maneuver_review_reports(prior_plan),
    do: SourceEntries.prior_plan(:maneuver_review, prior_plan)

  def prior_plan_maneuver_review_direct_reports(prior_plan),
    do: SourceEntries.prior_plan_direct(:maneuver_review, prior_plan)

  def prior_plan_timeline_feedback_reports(prior_plan),
    do: SourceEntries.prior_plan(:timeline_feedback, prior_plan)

  def prior_plan_operational_timeline_reports(prior_plan),
    do: SourceEntries.prior_plan(:operational_timeline, prior_plan)

  defdelegate command_window_source_metadata(reports_with_sources, feedback_rows, opts),
    to: SourceMetadata

  defdelegate maneuver_review_source_metadata(
                reports_with_sources,
                feedback_rows,
                source_rows,
                extra_metadata,
                opts
              ),
              to: SourceMetadata

  defdelegate operational_timeline_source_metadata(reports_with_sources, feedback_rows, opts),
    to: SourceMetadata

  defdelegate timeline_feedback_source_metadata(reports_with_sources, opts), to: SourceMetadata
  defdelegate timeline_feedback_report_row_count(report), to: SourceMetadata
end
