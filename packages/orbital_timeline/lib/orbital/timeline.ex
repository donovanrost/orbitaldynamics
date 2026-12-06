defmodule Orbital.Timeline do
  @moduledoc """
  Public facade of the operational timeline: reports, diffs, transitions and preservation.

  Every function delegates to the module that implements it
  (`Timeline.Report`, `Integrity`, `Diff`, `Publication`, `Transition`, `ActivityState`,
  `Preservation` and `Model`).
  """

  defdelegate activity_approval_state(arg0, arg1), to: Orbital.Activity.Timeline.ActivityState
  defdelegate activity_lifecycle_state(arg0, arg1), to: Orbital.Activity.Timeline.ActivityState
  defdelegate activity_precondition_summary(arg0), to: Orbital.Activity.Timeline.ActivityState
  defdelegate activity_status_state(arg0, arg1), to: Orbital.Activity.Timeline.ActivityState
  defdelegate activity_transition(arg0, arg1), to: Orbital.Timeline.Transitions.Transition

  defdelegate apply_lifecycle_event(arg0, arg1, arg2 \\ []),
    to: Orbital.Timeline.Transitions.Transition

  defdelegate apply_lifecycle_event!(arg0, arg1, arg2 \\ []),
    to: Orbital.Timeline.Transitions.Transition

  defdelegate approval_transition(arg0, arg1), to: Orbital.Timeline.Transitions.Transition
  defdelegate capabilities(), to: Orbital.Activity.Timeline.Model
  defdelegate command_timeline_row?(arg0), to: Orbital.Activity.Timeline.Report

  defdelegate contact_timeline_row?(arg0),
    to: Orbital.Activity.Timeline.Rows,
    as: :contact?

  defdelegate dependency_impact_summary(arg0, arg1, arg2 \\ []),
    to: Orbital.Timeline.Transitions.Diff

  defdelegate diff_report(arg0), to: Orbital.Timeline.Transitions.Diff
  defdelegate diff_report(arg0, arg1, arg2 \\ []), to: Orbital.Timeline.Transitions.Diff
  defdelegate diff_summary(arg0), to: Orbital.Timeline.Transitions.Diff
  defdelegate diff_summary(arg0, arg1, arg2 \\ []), to: Orbital.Timeline.Transitions.Diff
  defdelegate integrity_report(arg0, arg1 \\ []), to: Orbital.Activity.Timeline.Integrity

  defdelegate lifecycle_state_summary(arg0, arg1, arg2 \\ []),
    to: Orbital.Activity.Timeline.ActivityState

  defdelegate model_limits(), to: Orbital.Activity.Timeline.Model
  defdelegate normalize_contact_direction(arg0), to: Orbital.Activity.Timeline.Report
  defdelegate operational_report(arg0, arg1 \\ []), to: Orbital.Activity.Timeline.Report
  defdelegate preservation_report(arg0, arg1 \\ []), to: Orbital.Activity.Timeline.Preservation
  defdelegate preservation_status(arg0, arg1 \\ []), to: Orbital.Activity.Timeline.Preservation
  defdelegate protection_decision(arg0, arg1 \\ []), to: Orbital.Activity.Timeline.Preservation
  defdelegate publication_summary(arg0, arg1 \\ []), to: Orbital.Timeline.Publication

  defdelegate replay_transition_application_report(arg0, arg1, arg2, arg3 \\ []),
    to: Orbital.Timeline.Transitions.TransitionApplication

  defdelegate status_transition(arg0, arg1), to: Orbital.Timeline.Transitions.Transition
  defdelegate timeline_link(arg0, arg1), to: Orbital.Timeline.Transitions.Diff

  defdelegate transition_activity_approval_status(arg0, arg1, arg2 \\ []),
    to: Orbital.Timeline.Transitions.Transition

  defdelegate transition_activity_approval_status!(arg0, arg1, arg2 \\ []),
    to: Orbital.Timeline.Transitions.Transition

  defdelegate transition_activity_status(arg0, arg1, arg2 \\ []),
    to: Orbital.Timeline.Transitions.Transition

  defdelegate transition_activity_status!(arg0, arg1, arg2 \\ []),
    to: Orbital.Timeline.Transitions.Transition

  defdelegate transition_application(arg0, arg1, arg2 \\ []),
    to: Orbital.Timeline.Transitions.TransitionApplication

  defdelegate transition_application_report(arg0),
    to: Orbital.Timeline.Transitions.TransitionApplication

  defdelegate transition_application_report(arg0, arg1, arg2 \\ []),
    to: Orbital.Timeline.Transitions.TransitionApplication

  defdelegate transition_application_summary(arg0),
    to: Orbital.Timeline.Transitions.TransitionApplication

  defdelegate transition_application_summary(arg0, arg1, arg2 \\ []),
    to: Orbital.Timeline.Transitions.TransitionApplication

  defdelegate transition_decision(arg0, arg1, arg2 \\ []),
    to: Orbital.Timeline.Transitions.Transition

  defdelegate transition_selected_activities(arg0),
    to: Orbital.Timeline.Transitions.TransitionApplication

  defdelegate transition_selected_activities(arg0, arg1, arg2 \\ []),
    to: Orbital.Timeline.Transitions.TransitionApplication
end
