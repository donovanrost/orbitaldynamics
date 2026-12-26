defmodule Orbital.Activity.Lifecycle do
  @moduledoc """
  The activity lifecycle: status, approval status and lifecycle events.

  This module is the single declaration of the lifecycle vocabularies and
  transition rules. It serves both representations of an activity: the
  `Orbital.Activity` struct (atom values) and timeline rows (string
  values in string-keyed maps). Vocabulary accessors take `:atom` (default) or
  `:string` as their form. Row-level policies live in the
  `Orbital.Activity.Lifecycle.*` submodules.
  """

  alias Orbital.Artifact.Encoding

  @protected_approval_statuses [:approved, :auto_approvable, :locked]
  @review_approval_statuses [:pending, :operator_review_required, :not_evaluated]
  @approval_statuses @protected_approval_statuses ++
                       @review_approval_statuses ++ [:blocked_by_policy, :not_required, :rejected]
  @executed_statuses [:completed, :partial, :executed]
  @terminal_exception_statuses [:missed, :failed, :canceled, :cancelled, :rejected]
  @activity_statuses Enum.uniq(
                       [:draft, :planned, :approved, :delayed, :invalid, :executing] ++
                         @executed_statuses ++ @terminal_exception_statuses ++ @approval_statuses
                     )
  @events [
    :approve,
    :reject,
    :lock,
    :start_execution,
    :record_execution,
    :record_completion,
    :record_partial,
    :record_failure,
    :record_miss,
    :delay,
    :cancel
  ]
  @event_aliases %{
    "abort" => :record_failure,
    "aborted" => :record_failure,
    "approved" => :approve,
    "cancelled" => :cancel,
    "canceled" => :cancel,
    "complete" => :record_completion,
    "completed" => :record_completion,
    "delay" => :delay,
    "delayed" => :delay,
    "done" => :record_completion,
    "dropped" => :record_failure,
    "error" => :record_failure,
    "execute" => :record_execution,
    "executed" => :record_execution,
    "fail" => :record_failure,
    "failed" => :record_failure,
    "failure" => :record_failure,
    "in_progress" => :start_execution,
    "lost" => :record_failure,
    "miss" => :record_miss,
    "missed" => :record_miss,
    "no_contact" => :record_failure,
    "ok" => :record_completion,
    "partial" => :record_partial,
    "partially_completed" => :record_partial,
    "partially_executed" => :record_partial,
    "skipped" => :record_miss,
    "started" => :start_execution,
    "success" => :record_completion,
    "succeeded" => :record_completion,
    "running" => :start_execution,
    "rejected" => :reject,
    "timed_out" => :record_failure,
    "timeout" => :record_failure
  }
  @activity_status_aliases %{
    "abort" => :failed,
    "aborted" => :failed,
    "complete" => :completed,
    "done" => :completed,
    "dropped" => :failed,
    "error" => :failed,
    "fail" => :failed,
    "failure" => :failed,
    "in_progress" => :executing,
    "lost" => :failed,
    "no_contact" => :failed,
    "ok" => :completed,
    "partially_completed" => :partial,
    "partially_executed" => :partial,
    "running" => :executing,
    "skipped" => :missed,
    "started" => :executing,
    "success" => :completed,
    "succeeded" => :completed,
    "timed_out" => :failed,
    "timeout" => :failed
  }
  @approval_status_aliases %{
    "auto_approve" => :auto_approvable,
    "auto_approved" => :approved,
    "blocked" => :blocked_by_policy,
    "blocked_by_rule" => :blocked_by_policy,
    "no_review" => :not_required,
    "no_review_required" => :not_required,
    "none" => :not_required,
    "operator_review" => :operator_review_required,
    "pending_review" => :operator_review_required,
    "policy_blocked" => :blocked_by_policy,
    "requires_review" => :operator_review_required,
    "review" => :operator_review_required,
    "review_required" => :operator_review_required,
    "under_review" => :operator_review_required
  }

  @executed_statuses_s Enum.map(@executed_statuses, &Atom.to_string/1)
  @terminal_exception_statuses_s Enum.map(@terminal_exception_statuses, &Atom.to_string/1)
  @protected_approval_statuses_s Enum.map(@protected_approval_statuses, &Atom.to_string/1)
  @review_approval_statuses_s Enum.map(@review_approval_statuses, &Atom.to_string/1)
  @activity_statuses_s Enum.map(@activity_statuses, &Atom.to_string/1)

  @approval_statuses_s Enum.map(@approval_statuses, &Atom.to_string/1)
  @events_s Enum.map(@events, &Atom.to_string/1)
  @status_preserving @executed_statuses ++ @terminal_exception_statuses
  @status_preserving_s @executed_statuses_s ++ @terminal_exception_statuses_s
  @event_aliases_s Map.new(@event_aliases, fn {k, v} -> {k, Atom.to_string(v)} end)
  @activity_status_aliases_s Map.new(@activity_status_aliases, fn {k, v} ->
                               {k, Atom.to_string(v)}
                             end)
  @approval_status_aliases_s Map.new(@approval_status_aliases, fn {k, v} ->
                               {k, Atom.to_string(v)}
                             end)

  @type form :: :atom | :string

  @doc "Approval statuses that protect an activity from automatic change."
  def protected_approval_statuses(form \\ :atom)
  def protected_approval_statuses(:atom), do: @protected_approval_statuses
  def protected_approval_statuses(:string), do: @protected_approval_statuses_s

  @doc "Approval statuses that still need an operator decision."
  def review_approval_statuses(form \\ :atom)
  def review_approval_statuses(:atom), do: @review_approval_statuses
  def review_approval_statuses(:string), do: @review_approval_statuses_s

  @doc "All approval statuses."
  def approval_statuses(form \\ :atom)
  def approval_statuses(:atom), do: @approval_statuses
  def approval_statuses(:string), do: @approval_statuses_s

  @doc "All activity statuses."
  def activity_statuses(form \\ :atom)
  def activity_statuses(:atom), do: @activity_statuses
  def activity_statuses(:string), do: @activity_statuses_s

  @doc "Statuses recording that execution happened."
  def executed_statuses(form \\ :atom)
  def executed_statuses(:atom), do: @executed_statuses
  def executed_statuses(:string), do: @executed_statuses_s

  @doc "Terminal statuses recording an exception (missed, failed, canceled, rejected)."
  def terminal_exception_statuses(form \\ :atom)
  def terminal_exception_statuses(:atom), do: @terminal_exception_statuses
  def terminal_exception_statuses(:string), do: @terminal_exception_statuses_s

  @doc "Statuses an approval update must not overwrite (executed plus terminal exception)."
  def status_preserving(form \\ :atom)
  def status_preserving(:atom), do: @status_preserving
  def status_preserving(:string), do: @status_preserving_s

  @doc "Lifecycle events."
  def events(form \\ :atom)
  def events(:atom), do: @events
  def events(:string), do: @events_s

  @doc "Lifecycle event aliases, mapped to event atoms (or their strings)."
  def event_aliases(form \\ :atom)
  def event_aliases(:atom), do: @event_aliases
  def event_aliases(:string), do: @event_aliases_s

  @doc "Activity status aliases."
  def activity_status_aliases(form \\ :atom)
  def activity_status_aliases(:atom), do: @activity_status_aliases
  def activity_status_aliases(:string), do: @activity_status_aliases_s

  @doc "Approval status aliases."
  def approval_status_aliases(form \\ :atom)
  def approval_status_aliases(:atom), do: @approval_status_aliases
  def approval_status_aliases(:string), do: @approval_status_aliases_s

  @doc "True when a normalized row status records execution."
  def executed?(status), do: status in @executed_statuses_s

  @doc "Statuses from which a repairable replacement is expected."
  def repairable?(status),
    do: status in ["missed", "failed", "delayed", "canceled", "cancelled", "rejected"]

  # -- Atom form: transition rules used by the Activity struct --

  def status_review(status, status, _status_preserving),
    do: {true, false, "status_unchanged"}

  def status_review(:invalid, _to, _status_preserving),
    do: {false, true, "invalid_status_change_requires_review"}

  def status_review(_from, :invalid, _status_preserving),
    do: {false, true, "invalid_status_requires_review"}

  def status_review(:blocked_by_policy, _to, _status_preserving),
    do: {false, true, "blocked_status_clear_requires_review"}

  def status_review(_from, :blocked_by_policy, _status_preserving),
    do: {false, true, "policy_block_requires_review"}

  def status_review(from, _to, status_preserving) do
    if from in status_preserving do
      {false, true, "terminal_or_executed_status_change_requires_review"}
    else
      {true, false, "status_transition_allowed"}
    end
  end

  def status_category(status, status_preserving, activity_statuses) do
    cond do
      status in status_preserving -> "terminal_or_executed"
      status == :blocked_by_policy -> "blocked"
      status == :invalid -> "invalid"
      status == :executing -> "executing"
      status == :delayed -> "repairable"
      status in activity_statuses -> "planned"
    end
  end

  def approval_review(status, status),
    do: {true, false, "approval_status_unchanged"}

  def approval_review(:blocked_by_policy, _to),
    do: {false, true, "blocked_approval_clear_requires_review"}

  def approval_review(:rejected, _to),
    do: {false, true, "rejected_approval_clear_requires_review"}

  def approval_review(:locked, _to),
    do: {false, true, "locked_approval_change_requires_review"}

  def approval_review(_from, to) when to in [:approved, :auto_approvable],
    do: {false, true, "approval_grant_requires_operator_authority"}

  def approval_review(_from, :not_required),
    do: {false, true, "approval_review_clear_requires_operator_authority"}

  def approval_review(_from, _to),
    do: {true, false, "approval_transition_allowed"}

  def approval_category(status) do
    cond do
      status in [:approved, :auto_approvable] -> "approval_granted"
      status in [:pending, :operator_review_required] -> "review_required"
      status == :not_evaluated -> "not_evaluated"
      status == :not_required -> "not_required"
      status == :blocked_by_policy -> "blocked"
      status == :locked -> "locked"
      status == :rejected -> "rejected"
    end
  end

  def event!(event, aliases, events) when is_atom(event) do
    event
    |> Atom.to_string()
    |> event!(aliases, events)
  end

  def event!(event, aliases, events) when is_binary(event) do
    normalized =
      event
      |> String.trim()
      |> String.downcase()
      |> String.replace(~r/[\s-]+/, "_")

    cond do
      Map.has_key?(aliases, normalized) ->
        Map.fetch!(aliases, normalized)

      event = Enum.find(events, &(Atom.to_string(&1) == normalized)) ->
        event

      true ->
        invalid_event!(events)
    end
  end

  def event!(_event, _aliases, events), do: invalid_event!(events)

  defp invalid_event!(events) do
    raise ArgumentError, "lifecycle event must be one of #{inspect(events)}"
  end

  # -- String form: normalization of timeline rows --

  @doc "Normalizes a status/event token: trims, downcases, and snake-cases separators."
  def normalize_token(value) when value in @activity_statuses_s or value in @approval_statuses_s,
    do: value

  def normalize_token(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
  end

  def normalize_token(value) when is_atom(value) do
    value |> Atom.to_string() |> normalize_token()
  end

  def normalize_token(value), do: Encoding.encode_scalar(value)

  @doc "Resolves a lifecycle event token to its string event name, or raises."
  def event_string!(event) do
    normalized = normalize_token(event)
    events = events(:string)

    cond do
      aliased_event = Map.get(event_aliases(:string), normalized) ->
        aliased_event

      normalized in events ->
        normalized

      true ->
        raise ArgumentError, "lifecycle event must be one of #{inspect(events)}"
    end
  end

  @doc "Sets the row status unless the row already holds an executed or terminal-exception status."
  def put_status_unless_preserved(activity, status) do
    if row_status(activity) in status_preserving(:string) do
      activity
    else
      Map.put(activity, "status", status)
    end
  end

  @doc "Normalized status of a timeline row."
  def row_status(activity)
      when is_map(activity) and not is_map_key(activity, "status") and
             not is_map_key(activity, "metadata"),
      do: "planned"

  def row_status(activity) do
    activity
    |> Map.get("status", get_in(activity, ["metadata", "status"]) || "planned")
    |> normalize_aliased(activity_status_aliases(:string))
  end

  @doc "Normalized approval status of a timeline row."
  def row_approval_status(activity)
      when is_map(activity) and not is_map_key(activity, "approval_status") and
             not is_map_key(activity, "metadata"),
      do: "not_evaluated"

  def row_approval_status(activity) do
    activity
    |> Map.get(
      "approval_status",
      get_in(activity, ["metadata", "approval_status"]) || "not_evaluated"
    )
    |> normalize_aliased(approval_status_aliases(:string))
  end

  @doc "Category of a normalized row status."
  def row_status_category(nil), do: nil
  def row_status_category(status) when status in @executed_statuses_s, do: "executed"

  def row_status_category(status) when status in @terminal_exception_statuses_s,
    do: "terminal_exception"

  def row_status_category("blocked_by_policy"), do: "blocked"
  def row_status_category("delayed"), do: "repairable"
  def row_status_category(status) when status in @activity_statuses_s, do: "planned"
  def row_status_category(_status), do: "other"

  @doc "Category of a normalized row approval status."
  def row_approval_category(nil), do: nil
  def row_approval_category(status) when status in @protected_approval_statuses_s, do: "protected"

  def row_approval_category(status) when status in @review_approval_statuses_s,
    do: "review_required"

  def row_approval_category("blocked_by_policy"), do: "blocked"
  def row_approval_category("rejected"), do: "rejected"
  def row_approval_category(_status), do: "other"

  @doc "True when a normalized status is unsupported (non-nil and not in the vocabulary)."
  def unsupported_activity_status?(nil), do: false
  def unsupported_activity_status?(status), do: status not in activity_statuses(:string)

  @doc "True when a normalized approval status is unsupported."
  def unsupported_approval_status?(nil), do: false
  def unsupported_approval_status?(status), do: status not in approval_statuses(:string)

  defp normalize_aliased(value, aliases) do
    normalized = normalize_token(value)
    Map.get(aliases, normalized, normalized)
  end
end
