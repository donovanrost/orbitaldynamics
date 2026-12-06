defmodule OrbitalDynamics.Timeline.FeedbackVocabulary do
  @moduledoc """
  The vocabulary of planned-versus-realized timeline feedback rows.

  Timeline artifacts (`timeline_activity_state.v2` and its siblings) and
  `timeline_feedback_report.v2` share one row shape. The vocabulary that shape
  draws on lives here, in the layer that owns the timeline, so contracts for
  timeline artifacts do not read it from the campaign-layer reconciler
  (`OrbitalDynamics.TimelineFeedback`, which reads it from here as well).
  """

  @report_statuses ~w(matched planned_only realized_only)
  @match_strategies ~w(
    activity_id
    ambiguous_timeline_id
    planned_activity_id
    timeline_id
    unmatched_planned
    unmatched_realized
  )
  @planned_protection_decisions ~w(mutable preserve review_change)
  @realized_terminal_statuses ~w(completed executed partial missed failed delayed canceled cancelled rejected)
  @known_limits [
    :artifact_level_only,
    :no_schedule_mutation,
    :no_command_execution,
    :no_operator_authority_decision,
    :timing_deltas_require_declared_actual_times
  ]

  @doc "Row `status` values of a feedback report."
  def report_statuses, do: @report_statuses

  @doc "How a planned activity was matched to realized feedback."
  def match_strategies, do: @match_strategies

  @doc "Protection decisions a planned activity can carry into feedback."
  def planned_protection_decisions, do: @planned_protection_decisions

  @doc "Realized statuses a feedback row may report."
  def realized_terminal_statuses, do: @realized_terminal_statuses

  @doc "Declared limits of the feedback report model, as atoms."
  def known_limits, do: @known_limits

  @doc "Declared limits of the feedback report model, as artifact strings."
  def model_limits, do: Enum.map(@known_limits, &Atom.to_string/1)
end
