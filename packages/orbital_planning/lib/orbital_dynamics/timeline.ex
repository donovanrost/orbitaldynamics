defmodule OrbitalDynamics.Timeline do
  @moduledoc """
  Public facade of the operational timeline: reports, diffs, transitions and preservation.

  Every function delegates to the module that implements it
  (`Timeline.Report`, `Integrity`, `Diff`, `Publication`, `Transition`, `ActivityState`,
  `Preservation` and `Model`).
  """

  defdelegate activity_approval_state(arg0, arg1), to: OrbitalDynamics.Timeline.ActivityState
  defdelegate activity_lifecycle_state(arg0, arg1), to: OrbitalDynamics.Timeline.ActivityState
  defdelegate activity_precondition_summary(arg0), to: OrbitalDynamics.Timeline.ActivityState
  defdelegate activity_status_state(arg0, arg1), to: OrbitalDynamics.Timeline.ActivityState
  defdelegate activity_transition(arg0, arg1), to: OrbitalDynamics.Timeline.Transition

  defdelegate apply_lifecycle_event(arg0, arg1, arg2 \\ []),
    to: OrbitalDynamics.Timeline.Transition

  defdelegate apply_lifecycle_event!(arg0, arg1, arg2 \\ []),
    to: OrbitalDynamics.Timeline.Transition

  defdelegate approval_transition(arg0, arg1), to: OrbitalDynamics.Timeline.Transition
  defdelegate capabilities(), to: OrbitalDynamics.Timeline.Model
  defdelegate command_timeline_row?(arg0), to: OrbitalDynamics.Timeline.Report

  defdelegate contact_timeline_row?(arg0),
    to: OrbitalDynamics.Timeline.Rows,
    as: :contact?

  defdelegate dependency_impact_summary(arg0, arg1, arg2 \\ []), to: OrbitalDynamics.Timeline.Diff
  defdelegate diff_report(arg0), to: OrbitalDynamics.Timeline.Diff
  defdelegate diff_report(arg0, arg1, arg2 \\ []), to: OrbitalDynamics.Timeline.Diff
  defdelegate diff_summary(arg0), to: OrbitalDynamics.Timeline.Diff
  defdelegate diff_summary(arg0, arg1, arg2 \\ []), to: OrbitalDynamics.Timeline.Diff
  defdelegate integrity_report(arg0, arg1 \\ []), to: OrbitalDynamics.Timeline.Integrity

  defdelegate lifecycle_state_summary(arg0, arg1, arg2 \\ []),
    to: OrbitalDynamics.Timeline.ActivityState

  defdelegate model_limits(), to: OrbitalDynamics.Timeline.Model
  defdelegate normalize_contact_direction(arg0), to: OrbitalDynamics.Timeline.Report
  defdelegate operational_report(arg0, arg1 \\ []), to: OrbitalDynamics.Timeline.Report
  defdelegate preservation_report(arg0, arg1 \\ []), to: OrbitalDynamics.Timeline.Preservation
  defdelegate preservation_status(arg0, arg1 \\ []), to: OrbitalDynamics.Timeline.Preservation
  defdelegate protection_decision(arg0, arg1 \\ []), to: OrbitalDynamics.Timeline.Preservation
  defdelegate publication_summary(arg0, arg1 \\ []), to: OrbitalDynamics.Timeline.Publication

  defdelegate replay_transition_application_report(arg0, arg1, arg2, arg3 \\ []),
    to: OrbitalDynamics.Timeline.TransitionApplication

  defdelegate status_transition(arg0, arg1), to: OrbitalDynamics.Timeline.Transition
  defdelegate timeline_link(arg0, arg1), to: OrbitalDynamics.Timeline.Diff

  defdelegate transition_activity_approval_status(arg0, arg1, arg2 \\ []),
    to: OrbitalDynamics.Timeline.Transition

  defdelegate transition_activity_approval_status!(arg0, arg1, arg2 \\ []),
    to: OrbitalDynamics.Timeline.Transition

  defdelegate transition_activity_status(arg0, arg1, arg2 \\ []),
    to: OrbitalDynamics.Timeline.Transition

  defdelegate transition_activity_status!(arg0, arg1, arg2 \\ []),
    to: OrbitalDynamics.Timeline.Transition

  defdelegate transition_application(arg0, arg1, arg2 \\ []),
    to: OrbitalDynamics.Timeline.TransitionApplication

  defdelegate transition_application_report(arg0),
    to: OrbitalDynamics.Timeline.TransitionApplication

  defdelegate transition_application_report(arg0, arg1, arg2 \\ []),
    to: OrbitalDynamics.Timeline.TransitionApplication

  defdelegate transition_application_summary(arg0),
    to: OrbitalDynamics.Timeline.TransitionApplication

  defdelegate transition_application_summary(arg0, arg1, arg2 \\ []),
    to: OrbitalDynamics.Timeline.TransitionApplication

  defdelegate transition_decision(arg0, arg1, arg2 \\ []), to: OrbitalDynamics.Timeline.Transition

  defdelegate transition_selected_activities(arg0),
    to: OrbitalDynamics.Timeline.TransitionApplication

  defdelegate transition_selected_activities(arg0, arg1, arg2 \\ []),
    to: OrbitalDynamics.Timeline.TransitionApplication
end
