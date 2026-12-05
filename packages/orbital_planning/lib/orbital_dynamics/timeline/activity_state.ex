defmodule OrbitalDynamics.Timeline.ActivityState do
  @moduledoc """
  Builds per-activity state artifacts (status, approval, lifecycle, preconditions) and the lifecycle state summary.
  """

  alias Orbital.Artifact.Encoding

  @activity_precondition_summary_schema_contract OrbitalDynamics.Timeline.Model.activity_precondition_summary_schema_contract()
  @activity_status_state_schema_contract OrbitalDynamics.Timeline.Model.activity_status_state_schema_contract()
  @activity_approval_state_schema_contract OrbitalDynamics.Timeline.Model.activity_approval_state_schema_contract()
  @activity_lifecycle_state_schema_contract OrbitalDynamics.Timeline.Model.activity_lifecycle_state_schema_contract()
  @lifecycle_state_summary_schema_contract OrbitalDynamics.Timeline.Model.lifecycle_state_summary_schema_contract()

  @doc """
  Summarizes state and resource preconditions carried by one timeline activity.

  The summary matches the precondition status/count fields emitted by
  `operational_timeline_row/2`. It is artifact-only: it does not mutate
  schedules, reserve resources, grant operator authority, or execute commands.
  """
  def activity_precondition_summary(activity) do
    case OrbitalDynamics.Activity.Normalize.activity_input_to_map(activity, 1) do
      {:ok, activity} ->
        activity = OrbitalDynamics.Activity.Normalize.activity_to_map(activity)
        timeline_identity = OrbitalDynamics.Activity.Normalize.valid_timeline_identity(activity)

        activity
        |> OrbitalDynamics.Activity.Normalize.activity_precondition_row_summary()
        |> Map.merge(%{
          "schema_contract" => @activity_precondition_summary_schema_contract,
          "model" => "artifact_only_timeline_activity_precondition_summary",
          "validation_level" => "artifact_contract",
          "model_limits" => OrbitalDynamics.Timeline.Model.model_limits(),
          "activity_id" => OrbitalDynamics.Activity.Normalize.activity_id(activity),
          "timeline_id" => Map.get(timeline_identity, "timeline_id"),
          "activity_type" => Map.get(activity, "type"),
          "timeline_identity" => timeline_identity,
          "assumptions" => %{
            "execution_boundary" => "artifact_only_no_schedule_mutation",
            "operator_authority" => "not_granted_by_precondition_summary",
            "resource_authority" => "not_reserved_by_precondition_summary"
          }
        })
        |> Map.merge(OrbitalDynamics.Activity.Normalize.activity_dependency_context(activity))
        |> Encoding.compact_map()

      {:error, row} ->
        %{
          "schema_contract" => @activity_precondition_summary_schema_contract,
          "model" => "artifact_only_timeline_activity_precondition_summary",
          "validation_level" => "artifact_contract",
          "model_limits" => OrbitalDynamics.Timeline.Model.model_limits(),
          "activity_id" => row["activity_id"],
          "timeline_id" => row["timeline_id"],
          "activity_type" => row["activity_type"],
          "precondition_status" => "review_required",
          "blocked_precondition_count" => 0,
          "review_precondition_count" => 0,
          "blocked_precondition_types" => [],
          "review_precondition_types" => [],
          "preconditions" => [],
          "timeline_identity" => row["timeline_identity"],
          "invalid_activity_input" => true,
          "invalid_activity_input_reason" => row["invalid_activity_input_reason"],
          "source_activity" => row["source_activity"],
          "assumptions" => %{
            "execution_boundary" => "artifact_only_no_schedule_mutation",
            "operator_authority" => "not_granted_by_precondition_summary",
            "resource_authority" => "not_reserved_by_precondition_summary",
            "input_review" => "invalid_activity_input_requires_timeline_integrity_review"
          }
        }
        |> Encoding.compact_map()
    end
  end

  @doc """
  Normalizes planned and realized activity status into a compact state surface.

  The helper reuses the same status aliases and transition semantics as
  `status_transition/2`, then exposes the review and import decision fields
  adapters need without mutating schedules, approving work, or executing
  commands.
  """
  def activity_status_state(planned_activity, realized_activity) do
    planned_activity = optional_activity_state_input(planned_activity, 1)
    realized_activity = optional_activity_state_input(realized_activity, 2)

    if is_nil(planned_activity) and is_nil(realized_activity) do
      raise ArgumentError, "planned or realized activity is required"
    end

    planned_status =
      planned_activity && OrbitalDynamics.Activity.Lifecycle.row_status(planned_activity)

    realized_status =
      realized_activity && OrbitalDynamics.Activity.Lifecycle.row_status(realized_activity)

    status_transition = activity_state_status_transition(planned_activity, realized_activity)
    transition_decision = status_state_transition_decision(status_transition)

    %{
      "schema_contract" => @activity_status_state_schema_contract,
      "model" => "artifact_only_timeline_activity_status_state",
      "model_limits" => OrbitalDynamics.Timeline.Model.model_limits(),
      "validation_level" => "artifact_contract",
      "activity_id" => status_state_activity_id(planned_activity, realized_activity),
      "planned_activity_id" => planned_activity && state_activity_id(planned_activity),
      "realized_activity_id" => realized_activity && state_activity_id(realized_activity),
      "timeline_id" => status_state_timeline_id(planned_activity, realized_activity),
      "planned_timeline_id" => planned_activity && state_timeline_id(planned_activity),
      "realized_timeline_id" => realized_activity && state_timeline_id(realized_activity),
      "planned_status" => planned_status,
      "realized_status" => realized_status,
      "planned_status_category" =>
        OrbitalDynamics.Activity.Lifecycle.row_status_category(planned_status),
      "realized_status_category" =>
        OrbitalDynamics.Activity.Lifecycle.row_status_category(realized_status),
      "status_transition" => status_transition,
      "transition_decision" => transition_decision,
      "review_required" => status_state_review_required?(status_transition),
      "required_operator_action" => status_state_required_operator_action(transition_decision),
      "operator_action_reason" => status_state_operator_action_reason(status_transition),
      "import_action" => status_state_import_action(transition_decision),
      "invalid_activity_input" => invalid_activity_state?(planned_activity, realized_activity),
      "invalid_activity_input_count" =>
        invalid_activity_state_count(planned_activity, realized_activity),
      "invalid_activity_input_reasons" =>
        invalid_activity_state_reasons(planned_activity, realized_activity),
      "planned_activity_context" =>
        planned_activity && OrbitalDynamics.Activity.Normalize.activity_context(planned_activity),
      "realized_activity_context" =>
        realized_activity &&
          OrbitalDynamics.Activity.Normalize.activity_context(realized_activity),
      "assumptions" => %{
        "artifact_only" => true,
        "no_schedule_mutation" => true,
        "no_operator_authority_grant" => true,
        "no_command_execution" => true
      }
    }
    |> Encoding.compact_map()
  end

  @doc """
  Normalizes planned and realized activity approval status into a compact state surface.

  The helper reuses the same approval aliases and transition semantics as
  `approval_transition/2`, then exposes the review and import decision fields
  adapters need without mutating schedules, granting operator authority, or
  executing commands.
  """
  def activity_approval_state(planned_activity, realized_activity) do
    planned_activity = optional_activity_state_input(planned_activity, 1)
    realized_activity = optional_activity_state_input(realized_activity, 2)

    if is_nil(planned_activity) and is_nil(realized_activity) do
      raise ArgumentError, "planned or realized activity is required"
    end

    planned_approval_status =
      planned_activity &&
        OrbitalDynamics.Activity.Lifecycle.row_approval_status(planned_activity)

    realized_approval_status =
      realized_activity &&
        OrbitalDynamics.Activity.Lifecycle.row_approval_status(realized_activity)

    approval_transition = activity_state_approval_transition(planned_activity, realized_activity)

    transition_decision = status_state_transition_decision(approval_transition)

    %{
      "schema_contract" => @activity_approval_state_schema_contract,
      "model" => "artifact_only_timeline_activity_approval_state",
      "model_limits" => OrbitalDynamics.Timeline.Model.model_limits(),
      "validation_level" => "artifact_contract",
      "activity_id" => status_state_activity_id(planned_activity, realized_activity),
      "planned_activity_id" => planned_activity && state_activity_id(planned_activity),
      "realized_activity_id" => realized_activity && state_activity_id(realized_activity),
      "timeline_id" => status_state_timeline_id(planned_activity, realized_activity),
      "planned_timeline_id" => planned_activity && state_timeline_id(planned_activity),
      "realized_timeline_id" => realized_activity && state_timeline_id(realized_activity),
      "planned_approval_status" => planned_approval_status,
      "realized_approval_status" => realized_approval_status,
      "planned_approval_category" =>
        OrbitalDynamics.Activity.Lifecycle.row_approval_category(planned_approval_status),
      "realized_approval_category" =>
        OrbitalDynamics.Activity.Lifecycle.row_approval_category(realized_approval_status),
      "approval_transition" => approval_transition,
      "transition_decision" => transition_decision,
      "review_required" => status_state_review_required?(approval_transition),
      "required_operator_action" => approval_state_required_operator_action(transition_decision),
      "operator_action_reason" => approval_state_operator_action_reason(approval_transition),
      "import_action" => status_state_import_action(transition_decision),
      "invalid_activity_input" => invalid_activity_state?(planned_activity, realized_activity),
      "invalid_activity_input_count" =>
        invalid_activity_state_count(planned_activity, realized_activity),
      "invalid_activity_input_reasons" =>
        invalid_activity_state_reasons(planned_activity, realized_activity),
      "planned_activity_context" =>
        planned_activity && OrbitalDynamics.Activity.Normalize.activity_context(planned_activity),
      "realized_activity_context" =>
        realized_activity &&
          OrbitalDynamics.Activity.Normalize.activity_context(realized_activity),
      "assumptions" => %{
        "artifact_only" => true,
        "no_schedule_mutation" => true,
        "no_operator_authority_grant" => true,
        "no_command_execution" => true
      }
    }
    |> Encoding.compact_map()
  end

  @doc """
  Normalizes planned and realized lifecycle state into one compact handoff.

  This combines the status-state, approval-state, lock/protection, and executed
  classifications used by the timeline helpers. It remains artifact-only: it
  does not mutate schedules, grant operator authority, import to Cadence, or
  execute commands.
  """
  def activity_lifecycle_state(planned_activity, realized_activity) do
    planned_activity = optional_activity_state_input(planned_activity, 1)
    realized_activity = optional_activity_state_input(realized_activity, 2)

    if is_nil(planned_activity) and is_nil(realized_activity) do
      raise ArgumentError, "planned or realized activity is required"
    end

    status_state = activity_status_state(planned_activity, realized_activity)
    approval_state = activity_approval_state(planned_activity, realized_activity)

    planned_status =
      planned_activity && OrbitalDynamics.Activity.Lifecycle.row_status(planned_activity)

    realized_status =
      realized_activity && OrbitalDynamics.Activity.Lifecycle.row_status(realized_activity)

    planned_approval_status =
      planned_activity &&
        OrbitalDynamics.Activity.Lifecycle.row_approval_status(planned_activity)

    realized_approval_status =
      realized_activity &&
        OrbitalDynamics.Activity.Lifecycle.row_approval_status(realized_activity)

    planned_protection =
      planned_activity &&
        OrbitalDynamics.Timeline.Preservation.protection_decision(planned_activity)

    realized_protection =
      realized_activity &&
        OrbitalDynamics.Timeline.Preservation.protection_decision(realized_activity)

    transition_decision =
      lifecycle_state_transition_decision(status_state, approval_state, [
        planned_protection,
        realized_protection
      ])

    required_operator_actions =
      lifecycle_state_required_operator_actions(
        status_state,
        approval_state,
        [planned_protection, realized_protection],
        transition_decision
      )

    %{
      "schema_contract" => @activity_lifecycle_state_schema_contract,
      "model" => "artifact_only_timeline_activity_lifecycle_state",
      "model_limits" => OrbitalDynamics.Timeline.Model.model_limits(),
      "validation_level" => "artifact_contract",
      "activity_id" => status_state_activity_id(planned_activity, realized_activity),
      "planned_activity_id" => planned_activity && state_activity_id(planned_activity),
      "realized_activity_id" => realized_activity && state_activity_id(realized_activity),
      "timeline_id" => status_state_timeline_id(planned_activity, realized_activity),
      "planned_timeline_id" => planned_activity && state_timeline_id(planned_activity),
      "realized_timeline_id" => realized_activity && state_timeline_id(realized_activity),
      "planned_status" => planned_status,
      "realized_status" => realized_status,
      "planned_status_category" =>
        OrbitalDynamics.Activity.Lifecycle.row_status_category(planned_status),
      "realized_status_category" =>
        OrbitalDynamics.Activity.Lifecycle.row_status_category(realized_status),
      "planned_approval_status" => planned_approval_status,
      "realized_approval_status" => realized_approval_status,
      "planned_approval_category" =>
        OrbitalDynamics.Activity.Lifecycle.row_approval_category(planned_approval_status),
      "realized_approval_category" =>
        OrbitalDynamics.Activity.Lifecycle.row_approval_category(realized_approval_status),
      "planned_locked" =>
        planned_activity && OrbitalDynamics.Activity.Normalize.activity_locked?(planned_activity),
      "realized_locked" =>
        realized_activity &&
          OrbitalDynamics.Activity.Normalize.activity_locked?(realized_activity),
      "planned_executed" =>
        planned_status && OrbitalDynamics.Activity.Lifecycle.executed?(planned_status),
      "realized_executed" =>
        realized_status && OrbitalDynamics.Activity.Lifecycle.executed?(realized_status),
      "status_transition" => Map.get(status_state, "status_transition"),
      "approval_transition" => Map.get(approval_state, "approval_transition"),
      "status_transition_decision" => Map.get(status_state, "transition_decision"),
      "approval_transition_decision" => Map.get(approval_state, "transition_decision"),
      "transition_decision" => transition_decision,
      "review_required" => transition_decision == "review",
      "required_operator_action" =>
        lifecycle_state_required_operator_action(required_operator_actions, transition_decision),
      "required_operator_actions" => required_operator_actions,
      "operator_action_reasons" =>
        lifecycle_state_operator_action_reasons(
          status_state,
          approval_state,
          [planned_protection, realized_protection]
        ),
      "import_action" => status_state_import_action(transition_decision),
      "invalid_activity_input" => invalid_activity_state?(planned_activity, realized_activity),
      "invalid_activity_input_count" =>
        invalid_activity_state_count(planned_activity, realized_activity),
      "invalid_activity_input_reasons" =>
        invalid_activity_state_reasons(planned_activity, realized_activity),
      "planned_protection_decision" => planned_protection,
      "realized_protection_decision" => realized_protection,
      "planned_activity_context" =>
        planned_activity && OrbitalDynamics.Activity.Normalize.activity_context(planned_activity),
      "realized_activity_context" =>
        realized_activity &&
          OrbitalDynamics.Activity.Normalize.activity_context(realized_activity),
      "assumptions" => %{
        "artifact_only" => true,
        "no_schedule_mutation" => true,
        "no_operator_authority_grant" => true,
        "no_cadence_import" => true,
        "no_command_execution" => true
      }
    }
    |> Encoding.compact_map()
  end

  @doc """
  Builds a compact artifact-only lifecycle-state summary for planned and realized activities.

  The helper pairs activities by durable timeline identity, reuses
  `activity_lifecycle_state/2` for unique pairs, and routes duplicate or invalid
  activity inputs as review rows. It does not mutate schedules, grant operator
  authority, import to Cadence, or execute commands.
  """
  def lifecycle_state_summary(planned_activities, realized_activities, opts \\ [])

  @doc false
  def lifecycle_state_summary(planned_activities, realized_activities, opts)
      when is_list(planned_activities) and is_list(realized_activities) do
    source = opts |> Keyword.get(:source, "timeline.lifecycle_state") |> to_string()
    {planned_rows, planned_by_timeline} = lifecycle_state_input_groups(planned_activities)
    {realized_rows, realized_by_timeline} = lifecycle_state_input_groups(realized_activities)

    rows =
      (Map.keys(planned_by_timeline) ++ Map.keys(realized_by_timeline))
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.with_index(1)
      |> Enum.map(fn {timeline_id, rank} ->
        OrbitalDynamics.Activity.Lifecycle.StateSummaryRowPolicy.build(
          timeline_id,
          rank,
          Map.get(planned_by_timeline, timeline_id, []),
          Map.get(realized_by_timeline, timeline_id, []),
          &activity_lifecycle_state/2,
          &OrbitalDynamics.Timeline.Rows.sorted_uniq/1
        )
      end)

    OrbitalDynamics.Activity.Lifecycle.StateSummaryPolicy.build(
      rows,
      planned_rows,
      realized_rows,
      source,
      @lifecycle_state_summary_schema_contract,
      OrbitalDynamics.Timeline.Model.model_limits(),
      &OrbitalDynamics.Timeline.Rows.sorted_uniq/1
    )
  end

  @doc false
  def lifecycle_state_summary(_planned_activities, _realized_activities, _opts),
    do: raise(ArgumentError, "planned and realized activities must be lists")

  defp lifecycle_state_input_groups(activities) do
    OrbitalDynamics.Activity.Lifecycle.StateInputPolicy.groups(
      activities,
      &OrbitalDynamics.Activity.Normalize.activity_input_to_map/2,
      &OrbitalDynamics.Activity.Normalize.activity_to_map/1,
      &OrbitalDynamics.Activity.Normalize.activity_timeline_id/1
    )
  end

  @doc false
  def activity_state_status_transition(planned_activity, realized_activity) do
    planned_status =
      planned_activity && OrbitalDynamics.Activity.Lifecycle.row_status(planned_activity)

    realized_status =
      realized_activity && OrbitalDynamics.Activity.Lifecycle.row_status(realized_activity)

    if invalid_activity_state?(planned_activity, realized_activity) do
      invalid_activity_state_transition(
        "status",
        planned_status,
        realized_status,
        &OrbitalDynamics.Activity.Lifecycle.row_status_category/1
      )
    else
      OrbitalDynamics.Activity.Lifecycle.TransitionPolicy.build(
        "status",
        planned_status,
        realized_status
      )
    end
  end

  @doc false
  def activity_state_approval_transition(planned_activity, realized_activity) do
    planned_approval_status =
      planned_activity &&
        OrbitalDynamics.Activity.Lifecycle.row_approval_status(planned_activity)

    realized_approval_status =
      realized_activity &&
        OrbitalDynamics.Activity.Lifecycle.row_approval_status(realized_activity)

    if invalid_activity_state?(planned_activity, realized_activity) do
      invalid_activity_state_transition(
        "approval_status",
        planned_approval_status,
        realized_approval_status,
        &OrbitalDynamics.Activity.Lifecycle.row_approval_category/1
      )
    else
      OrbitalDynamics.Activity.Lifecycle.TransitionPolicy.build(
        "approval_status",
        planned_approval_status,
        realized_approval_status
      )
    end
  end

  defp invalid_activity_state_transition(field, from, to, category_fun) do
    {transition_type, values} =
      cond do
        is_nil(from) -> {"added", %{"to" => to, "to_category" => category_fun.(to)}}
        is_nil(to) -> {"removed", %{"from" => from, "from_category" => category_fun.(from)}}
        true -> {"changed", %{"from" => from, "to" => to}}
      end

    %{
      "field" => field,
      "transition_type" => transition_type,
      "from_category" => from && category_fun.(from),
      "to_category" => to && category_fun.(to),
      "transition_category" => "invalid_activity_input",
      "requires_operator_review" => true,
      "operator_action_reason" => "invalid_activity_input"
    }
    |> Map.merge(values)
    |> Encoding.compact_map()
  end

  @doc false
  def optional_activity_state_input(activity, sequence) do
    OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.optional_input(
      activity,
      sequence,
      &OrbitalDynamics.Activity.Normalize.activity_to_map/1,
      &OrbitalDynamics.Activity.Normalize.activity_input_to_map/2
    )
  end

  defp invalid_activity_state?(planned_activity, realized_activity) do
    OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.invalid?(
      planned_activity,
      realized_activity
    )
  end

  defp invalid_activity_state_count(planned_activity, realized_activity) do
    OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.invalid_count(
      planned_activity,
      realized_activity
    )
  end

  defp invalid_activity_state_reasons(planned_activity, realized_activity) do
    OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.invalid_reasons(
      planned_activity,
      realized_activity,
      &OrbitalDynamics.Timeline.Rows.sorted_uniq/1
    )
  end

  defp state_activity_id(activity) do
    OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.state_activity_id(
      activity,
      &OrbitalDynamics.Activity.Normalize.activity_id/1
    )
  end

  defp state_timeline_id(activity) do
    OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.state_timeline_id(
      activity,
      &OrbitalDynamics.Activity.Normalize.activity_timeline_id/1
    )
  end

  defp status_state_activity_id(planned_activity, realized_activity) do
    OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.status_state_activity_id(
      planned_activity,
      realized_activity,
      &OrbitalDynamics.Activity.Normalize.activity_id/1
    )
  end

  defp status_state_timeline_id(planned_activity, realized_activity) do
    OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.status_state_timeline_id(
      planned_activity,
      realized_activity,
      &OrbitalDynamics.Activity.Normalize.activity_timeline_id/1
    )
  end

  defp status_state_transition_decision(status_transition) do
    OrbitalDynamics.Activity.Lifecycle.StatePolicy.status_state_transition_decision(
      status_transition
    )
  end

  defp status_state_review_required?(status_transition) do
    OrbitalDynamics.Activity.Lifecycle.StatePolicy.status_state_review_required?(
      status_transition
    )
  end

  defp status_state_required_operator_action(transition_decision) do
    OrbitalDynamics.Activity.Lifecycle.StatePolicy.status_state_required_operator_action(
      transition_decision
    )
  end

  defp status_state_operator_action_reason(status_transition) do
    OrbitalDynamics.Activity.Lifecycle.StatePolicy.status_state_operator_action_reason(
      status_transition
    )
  end

  defp status_state_import_action(transition_decision) do
    OrbitalDynamics.Activity.Lifecycle.StatePolicy.status_state_import_action(transition_decision)
  end

  defp approval_state_required_operator_action(transition_decision) do
    OrbitalDynamics.Activity.Lifecycle.StatePolicy.approval_state_required_operator_action(
      transition_decision
    )
  end

  defp approval_state_operator_action_reason(approval_transition) do
    OrbitalDynamics.Activity.Lifecycle.StatePolicy.approval_state_operator_action_reason(
      approval_transition
    )
  end

  defp lifecycle_state_transition_decision(status_state, approval_state, protections) do
    OrbitalDynamics.Activity.Lifecycle.StatePolicy.lifecycle_state_transition_decision(
      status_state,
      approval_state,
      protections
    )
  end

  defp lifecycle_state_required_operator_actions(
         status_state,
         approval_state,
         protections,
         transition_decision
       ) do
    OrbitalDynamics.Activity.Lifecycle.StatePolicy.lifecycle_state_required_operator_actions(
      status_state,
      approval_state,
      protections,
      transition_decision,
      &OrbitalDynamics.Timeline.Rows.sorted_uniq/1
    )
  end

  defp lifecycle_state_required_operator_action(actions, transition_decision) do
    OrbitalDynamics.Activity.Lifecycle.StatePolicy.lifecycle_state_required_operator_action(
      actions,
      transition_decision
    )
  end

  defp lifecycle_state_operator_action_reasons(status_state, approval_state, protections) do
    OrbitalDynamics.Activity.Lifecycle.StatePolicy.lifecycle_state_operator_action_reasons(
      status_state,
      approval_state,
      protections,
      &OrbitalDynamics.Timeline.Rows.sorted_uniq/1
    )
  end
end
