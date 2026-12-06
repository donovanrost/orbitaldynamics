defmodule Orbital.Timeline.Transitions.Transition do
  @moduledoc """
  Computes lifecycle transitions and applies transition decisions to single activities.
  """

  alias Orbital.Artifact.Encoding

  @doc """
  Builds the status and approval transition objects for a source/replacement pair.
  """
  def activity_transition(source_activity, replacement_activity) do
    source_activity =
      Orbital.Activity.Timeline.Normalize.OptionalInputPolicy.convert(source_activity)

    replacement_activity =
      Orbital.Activity.Timeline.Normalize.OptionalInputPolicy.convert(replacement_activity)

    %{
      "status_transition" => status_transition(source_activity, replacement_activity),
      "approval_transition" => approval_transition(source_activity, replacement_activity)
    }
    |> Encoding.compact_map()
  end

  @doc """
  Builds the typed activity-status transition object for a source/replacement pair.
  """
  def status_transition(source_activity, replacement_activity) do
    source_activity =
      Orbital.Activity.Timeline.Normalize.OptionalInputPolicy.convert(source_activity)

    replacement_activity =
      Orbital.Activity.Timeline.Normalize.OptionalInputPolicy.convert(replacement_activity)

    Orbital.Activity.Timeline.Lifecycle.TransitionPolicy.build(
      "status",
      source_activity && Orbital.Activity.Lifecycle.row_status(source_activity),
      replacement_activity &&
        Orbital.Activity.Lifecycle.row_status(replacement_activity)
    )
  end

  @doc """
  Returns a normalized timeline activity row with a safe lifecycle status transition.

  The helper is artifact state only: it reuses `status_transition/2` semantics,
  blocks transitions that require operator review, and does not mutate schedules,
  grant operator authority, or execute commands.
  """
  def transition_activity_status(activity, status, opts \\ [])

  @doc false
  def transition_activity_status(activity, status, opts)
      when is_map(activity) and is_list(opts) do
    source_activity = Orbital.Activity.Timeline.Normalize.activity_to_map(activity)
    replacement_activity = Map.put(source_activity, "status", status)

    transition =
      source_activity
      |> Orbital.Activity.Timeline.Lifecycle.InvalidStateInputPolicy.optional_input(1)
      |> Orbital.Activity.Timeline.ActivityState.activity_state_status_transition(
        Orbital.Activity.Timeline.Lifecycle.InvalidStateInputPolicy.optional_input(
          replacement_activity,
          2
        )
      )

    if Orbital.Activity.Timeline.Lifecycle.TransitionReviewPolicy.requires_operator_review?(
         transition
       ) do
      {:error, transition}
    else
      replacement_activity
      |> put_provenance(
        "transition_activity_status",
        "status",
        transition
      )
      |> Orbital.Activity.Timeline.Normalize.normalize_activity()
      |> Orbital.Timeline.Transitions.TransitionIntegrity.validate(opts)
    end
  end

  @doc false
  def transition_activity_status(_activity, _status, _opts),
    do: raise(ArgumentError, "activity must be a map or an Orbital.Activity struct")

  @doc """
  Returns a normalized timeline activity row with a safe lifecycle status transition.

  Raises when the transition would require operator review.
  """
  def transition_activity_status!(activity, status, opts \\ []) do
    case transition_activity_status(activity, status, opts) do
      {:ok, activity} ->
        activity

      {:error, transition} ->
        Orbital.Timeline.Transitions.TransitionIntegrity.raise_status_error!(transition)
    end
  end

  @doc """
  Builds the typed approval-status transition object for a source/replacement pair.
  """
  def approval_transition(source_activity, replacement_activity) do
    source_activity =
      Orbital.Activity.Timeline.Normalize.OptionalInputPolicy.convert(source_activity)

    replacement_activity =
      Orbital.Activity.Timeline.Normalize.OptionalInputPolicy.convert(replacement_activity)

    Orbital.Activity.Timeline.Lifecycle.TransitionPolicy.build(
      "approval_status",
      source_activity &&
        Orbital.Activity.Lifecycle.row_approval_status(source_activity),
      replacement_activity &&
        Orbital.Activity.Lifecycle.row_approval_status(replacement_activity)
    )
  end

  @doc """
  Returns a normalized timeline activity row with a safe approval-status transition.

  The helper is artifact state only: it reuses `approval_transition/2` semantics,
  blocks transitions that require operator review, and does not grant operator
  authority, mutate schedules, or execute commands.
  """
  def transition_activity_approval_status(activity, approval_status, opts \\ [])

  @doc false
  def transition_activity_approval_status(activity, approval_status, opts)
      when is_map(activity) and is_list(opts) do
    source_activity = Orbital.Activity.Timeline.Normalize.activity_to_map(activity)
    replacement_activity = Map.put(source_activity, "approval_status", approval_status)

    transition =
      source_activity
      |> Orbital.Activity.Timeline.Lifecycle.InvalidStateInputPolicy.optional_input(1)
      |> Orbital.Activity.Timeline.ActivityState.activity_state_approval_transition(
        Orbital.Activity.Timeline.Lifecycle.InvalidStateInputPolicy.optional_input(
          replacement_activity,
          2
        )
      )

    if Orbital.Activity.Timeline.Lifecycle.TransitionReviewPolicy.requires_operator_review?(
         transition
       ) do
      {:error, transition}
    else
      replacement_activity
      |> put_provenance(
        "transition_activity_approval_status",
        "approval_status",
        transition
      )
      |> Orbital.Activity.Timeline.Normalize.normalize_activity()
      |> Orbital.Timeline.Transitions.TransitionIntegrity.validate(opts)
    end
  end

  @doc false
  def transition_activity_approval_status(_activity, _approval_status, _opts),
    do: raise(ArgumentError, "activity must be a map or an Orbital.Activity struct")

  @doc """
  Returns a normalized timeline activity row with a safe approval-status transition.

  Raises when the transition would require operator review.
  """
  def transition_activity_approval_status!(activity, approval_status, opts \\ []) do
    case transition_activity_approval_status(activity, approval_status, opts) do
      {:ok, activity} ->
        activity

      {:error, transition} ->
        Orbital.Timeline.Transitions.TransitionIntegrity.raise_approval_status_error!(transition)
    end
  end

  @doc """
  Applies a normalized lifecycle event to one timeline activity row.

  The helper is artifact state only: it uses `Orbital.Activity` lifecycle
  event aliases to derive the replacement state, validates the resulting status
  and approval transitions with timeline review semantics, and does not mutate
  schedules, grant operator authority, or execute commands.
  """
  def apply_lifecycle_event(activity, event, opts \\ [])

  @doc false
  def apply_lifecycle_event(activity, event, opts) when is_map(activity) and is_list(opts) do
    source_activity = Orbital.Activity.Timeline.Normalize.activity_to_map(activity)

    replacement_activity =
      Orbital.Activity.Timeline.Lifecycle.EventPolicy.replacement_activity!(
        source_activity,
        event
      )

    source_state =
      Orbital.Activity.Timeline.Lifecycle.InvalidStateInputPolicy.optional_input(
        source_activity,
        1
      )

    replacement_state =
      Orbital.Activity.Timeline.Lifecycle.InvalidStateInputPolicy.optional_input(
        replacement_activity,
        2
      )

    status_transition =
      Orbital.Activity.Timeline.ActivityState.activity_state_status_transition(
        source_state,
        replacement_state
      )

    approval_transition =
      Orbital.Activity.Timeline.ActivityState.activity_state_approval_transition(
        source_state,
        replacement_state
      )

    case Orbital.Activity.Timeline.Lifecycle.EventPolicy.review_transition(
           status_transition,
           approval_transition
         ) do
      nil ->
        replacement_activity
        |> put_provenance(
          "apply_lifecycle_event",
          Orbital.Activity.Timeline.Lifecycle.EventPolicy.provenance_field(
            status_transition,
            approval_transition
          ),
          Orbital.Activity.Timeline.Lifecycle.EventPolicy.provenance_transition(
            status_transition,
            approval_transition
          )
        )
        |> Orbital.Activity.Timeline.Normalize.normalize_activity()
        |> Orbital.Timeline.Transitions.TransitionIntegrity.validate(opts)

      transition ->
        {:error, transition}
    end
  end

  @doc false
  def apply_lifecycle_event(_activity, _event, _opts),
    do: raise(ArgumentError, "activity must be a map or an Orbital.Activity struct")

  @doc """
  Applies a normalized lifecycle event to one timeline activity row.

  Raises when the resulting status or approval transition would require
  operator review.
  """
  def apply_lifecycle_event!(activity, event, opts \\ []) do
    case apply_lifecycle_event(activity, event, opts) do
      {:ok, activity} ->
        activity

      {:error, transition} ->
        Orbital.Timeline.Transitions.TransitionIntegrity.raise_lifecycle_event_error!(transition)
    end
  end

  @doc """
  Classifies the artifact-only transition decision for one proposed activity change.

  The helper reuses the same timeline-diff semantics as `diff_report/3` while
  returning only the decision surface that repair, review, and import adapters
  need for a single source/replacement pair. It does not mutate schedules,
  approve work, or execute commands.
  """
  def transition_decision(source_activity, replacement_activity, opts \\ []) do
    source_activity
    |> build(replacement_activity, opts)
    |> Orbital.Timeline.Transitions.TransitionIntegrity.gate(
      source_activity,
      replacement_activity,
      opts
    )
  end

  defp put_provenance(activity, helper, field, transition) do
    Map.put(
      activity,
      "transition_application_provenance",
      provenance(helper, field, transition)
    )
  end

  defp provenance(helper, field, nil) do
    %{
      "helper" => helper,
      "field" => field,
      "transition_type" => "unchanged",
      "requires_operator_review" => false,
      "operator_action_reason" => no_change_reason(field)
    }
  end

  defp provenance(helper, field, transition) when is_map(transition) do
    transition
    |> Map.take([
      "field",
      "transition_type",
      "from",
      "to",
      "transition_category",
      "requires_operator_review",
      "operator_action_reason"
    ])
    |> Map.put("helper", helper)
    |> Map.put_new("field", field)
    |> Map.put_new("requires_operator_review", false)
    |> Orbital.Artifact.Encoding.compact_map()
  end

  defp no_change_reason("approval_status"), do: "no_approval_status_change"

  defp no_change_reason(_field), do: "no_status_change"

  @doc false
  def build(source_activity, replacement_activity, opts) do
    source_activities = if is_nil(source_activity), do: [], else: [source_activity]
    replacement_activities = if is_nil(replacement_activity), do: [], else: [replacement_activity]

    source_activities
    |> transition_decision_report(
      replacement_activities,
      opts
    )
    |> summarize_transition_decision_rows()
  end

  defp transition_decision_report([], [], _opts) do
    %{"rows" => []}
  end

  defp transition_decision_report(source_activities, replacement_activities, opts) do
    Orbital.Timeline.Transitions.Diff.diff_report(source_activities, replacement_activities, opts)
  end

  defp summarize_transition_decision_rows(%{"rows" => []}) do
    %{
      "transition_decision" => "none",
      "transition_decision_reason" => "no_source_or_replacement_activity",
      "diff_status" => "unchanged",
      "requires_operator_review" => false,
      "changed_fields" => []
    }
  end

  defp summarize_transition_decision_rows(%{"rows" => [row]}) do
    row
    |> Map.take([
      "timeline_id",
      "diff_status",
      "transition_decision",
      "transition_decision_reason",
      "requires_operator_review",
      "required_operator_action",
      "reason",
      "changed_fields",
      "status_transition",
      "approval_transition",
      "source_activity_id",
      "replacement_activity_id",
      "source_activity_type",
      "replacement_activity_type",
      "source_status",
      "replacement_status",
      "source_approval_status",
      "replacement_approval_status",
      "source_locked",
      "replacement_locked",
      "source_protection_decision",
      "replacement_protection_decision",
      "source_timeline_identity",
      "replacement_timeline_identity"
    ])
    |> Orbital.Artifact.Encoding.compact_map()
  end

  defp summarize_transition_decision_rows(%{"rows" => rows})
       when is_list(rows) do
    %{
      "transition_decision" => "review",
      "transition_decision_reason" => "activity_transition_changes_timeline_identity",
      "diff_status" => "changed",
      "requires_operator_review" => true,
      "required_operator_action" => "review_activity_transition",
      "changed_fields" => ["timeline_identity"],
      "transition_row_count" => length(rows),
      "transition_rows" => Enum.map(rows, &summarize_transition_decision_rows(%{"rows" => [&1]}))
    }
  end
end
