defmodule OrbitalDynamics.CampaignPlanner.TimelineSourceReports do
  @moduledoc false

  # Timeline reports and summaries of a mission state or prior plan, by kind: the
  # `Families.Timeline*` declarations in the collect registry.

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def mission_state_timeline_diff_reports(mission_state),
    do: SourceEntries.mission_state(:timeline_diff, mission_state)

  def mission_state_timeline_integrity_reports(mission_state),
    do: SourceEntries.mission_state(:timeline_integrity, mission_state)

  def mission_state_timeline_dependency_impact_summaries(mission_state),
    do: SourceEntries.mission_state(:timeline_dependency_impact, mission_state)

  def mission_state_timeline_publication_summaries(mission_state),
    do: SourceEntries.mission_state(:timeline_publication, mission_state)

  def mission_state_timeline_lifecycle_state_summaries(mission_state),
    do: SourceEntries.mission_state(:timeline_lifecycle_state, mission_state)

  def mission_state_timeline_activity_lifecycle_states(mission_state),
    do: SourceEntries.mission_state(:timeline_activity_lifecycle_state, mission_state)

  def mission_state_timeline_activity_precondition_summaries(mission_state),
    do: SourceEntries.mission_state(:timeline_activity_precondition, mission_state)

  def mission_state_timeline_preservation_reports(mission_state),
    do: SourceEntries.mission_state(:timeline_preservation_report, mission_state)

  def mission_state_timeline_preservation_statuses(mission_state),
    do: SourceEntries.mission_state(:timeline_preservation_status, mission_state)

  def mission_state_timeline_transition_application_reports(mission_state),
    do: SourceEntries.mission_state(:timeline_transition_application, mission_state)

  def prior_plan_timeline_diff_reports(prior_plan),
    do: SourceEntries.prior_plan(:timeline_diff, prior_plan)

  def prior_plan_timeline_integrity_reports(prior_plan),
    do: SourceEntries.prior_plan(:timeline_integrity, prior_plan)

  def prior_plan_timeline_dependency_impact_summaries(prior_plan),
    do: SourceEntries.prior_plan(:timeline_dependency_impact, prior_plan)

  def prior_plan_timeline_publication_summaries(prior_plan),
    do: SourceEntries.prior_plan(:timeline_publication, prior_plan)

  def prior_plan_timeline_lifecycle_state_summaries(prior_plan),
    do: SourceEntries.prior_plan(:timeline_lifecycle_state, prior_plan)

  def prior_plan_timeline_activity_lifecycle_states(prior_plan),
    do: SourceEntries.prior_plan(:timeline_activity_lifecycle_state, prior_plan)

  def prior_plan_timeline_activity_precondition_summaries(prior_plan),
    do: SourceEntries.prior_plan(:timeline_activity_precondition, prior_plan)

  def prior_plan_timeline_preservation_reports(prior_plan),
    do: SourceEntries.prior_plan(:timeline_preservation_report, prior_plan)

  def prior_plan_timeline_preservation_statuses(prior_plan),
    do: SourceEntries.prior_plan(:timeline_preservation_status, prior_plan)

  def prior_plan_timeline_transition_application_reports(prior_plan),
    do: SourceEntries.prior_plan(:timeline_transition_application, prior_plan)

  defdelegate pressure_entries(entries), to: PressureRows
  defdelegate timeline_preservation_report_pressure_rows(reports), to: PressureRows
  defdelegate timeline_preservation_status_pressure_rows(statuses), to: PressureRows
  defdelegate timeline_transition_application_pressure_row(row), to: PressureRows

  defdelegate timeline_diff_pressure_rows(diff_reports, transition_application_reports),
    to: PressureRows

  defdelegate timeline_integrity_pressure_rows(reports), to: PressureRows
  defdelegate timeline_dependency_impact_pressure_rows(summaries), to: PressureRows
end
