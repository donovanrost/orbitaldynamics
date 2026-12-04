defmodule OrbitalDynamics.CampaignPlanner.ReviewSourceReports do
  @moduledoc false

  # Command window, maneuver review, operational timeline and timeline
  # feedback reports. Result artifacts and prior plan reports are read from
  # the mission state or prior plan as given (a nil one raises, atom keys
  # are not found).

  alias __MODULE__.SourceMetadata
  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @command_window_keys ["source_command_window_report", "command_window_report"]
  @maneuver_review_keys ["source_maneuver_review_report", "maneuver_review_report"]
  @operational_timeline_keys [
    "source_operational_timeline_report",
    "operational_timeline_report"
  ]
  @timeline_feedback_keys ["source_timeline_feedback_report", "timeline_feedback_report"]

  def command_window_reports(mission_state), do: reports(mission_state, @command_window_keys)
  def maneuver_review_reports(mission_state), do: reports(mission_state, @maneuver_review_keys)

  def operational_timeline_reports(mission_state),
    do: reports(mission_state, @operational_timeline_keys)

  def timeline_feedback_reports(mission_state),
    do: reports(mission_state, @timeline_feedback_keys)

  def prior_plan_command_window_reports(prior_plan),
    do: prior_plan_reports(prior_plan, @command_window_keys)

  def prior_plan_maneuver_review_reports(prior_plan),
    do: prior_plan_reports(prior_plan, @maneuver_review_keys)

  def prior_plan_maneuver_review_direct_reports(prior_plan),
    do: Collection.direct_maps(prior_plan, "prior_plan", @maneuver_review_keys)

  def prior_plan_timeline_feedback_reports(prior_plan),
    do: prior_plan_reports(prior_plan, @timeline_feedback_keys)

  def prior_plan_operational_timeline_reports(prior_plan),
    do: prior_plan_reports(prior_plan, @operational_timeline_keys)

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      for(key <- @command_window_keys ++ @maneuver_review_keys, do: {key, &direct(&1, key)})
    )
  end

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

  defp reports(mission_state, keys) do
    Collection.direct(Collection.stringified(mission_state), "mission_state", keys) ++
      Collection.embedded_by_key(mission_state, "mission_state", keys)
  end

  defp prior_plan_reports(prior_plan, keys) do
    Collection.direct_maps(prior_plan, "prior_plan", keys) ++
      Collection.embedded(prior_plan, "prior_plan", keys)
  end

  defp direct(mission_state, key),
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])
end
