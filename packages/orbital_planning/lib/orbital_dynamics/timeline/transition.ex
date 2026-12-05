defmodule OrbitalDynamics.Timeline.Transition do
  @moduledoc """
  Computes lifecycle transitions and applies transition decisions to activities.
  """

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.Timeline.RevisionReplay

  @transition_application_schema_contract OrbitalDynamics.Timeline.Model.transition_application_schema_contract()
  @transition_application_summary_schema_contract OrbitalDynamics.Timeline.Model.transition_application_summary_schema_contract()

  defp application_timeline_ids(applications, predicate) when is_list(applications) do
    OrbitalDynamics.Timeline.IdentityGroupingPolicy.application_timeline_ids(
      applications,
      predicate,
      &OrbitalDynamics.Timeline.Rows.sorted_uniq/1
    )
  end

  defp application_activity_ids(applications, predicate) when is_list(applications) do
    OrbitalDynamics.Timeline.IdentityGroupingPolicy.application_activity_ids(
      applications,
      predicate,
      &OrbitalDynamics.Timeline.Rows.sorted_uniq/1
    )
  end

  @doc """
  Builds the status and approval transition objects for a source/replacement pair.
  """
  def activity_transition(source_activity, replacement_activity) do
    source_activity = OrbitalDynamics.Timeline.Rows.optional_activity_to_map(source_activity)

    replacement_activity =
      OrbitalDynamics.Timeline.Rows.optional_activity_to_map(replacement_activity)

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
    source_activity = OrbitalDynamics.Timeline.Rows.optional_activity_to_map(source_activity)

    replacement_activity =
      OrbitalDynamics.Timeline.Rows.optional_activity_to_map(replacement_activity)

    OrbitalDynamics.Activity.Lifecycle.TransitionPolicy.build(
      "status",
      source_activity && OrbitalDynamics.Activity.Lifecycle.row_status(source_activity),
      replacement_activity &&
        OrbitalDynamics.Activity.Lifecycle.row_status(replacement_activity)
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
    source_activity = OrbitalDynamics.Activity.Normalize.activity_to_map(activity)
    replacement_activity = Map.put(source_activity, "status", status)

    transition =
      source_activity
      |> OrbitalDynamics.Timeline.ActivityState.optional_activity_state_input(1)
      |> OrbitalDynamics.Timeline.ActivityState.activity_state_status_transition(
        OrbitalDynamics.Timeline.ActivityState.optional_activity_state_input(
          replacement_activity,
          2
        )
      )

    if OrbitalDynamics.Timeline.Diff.transition_requires_operator_review?(transition) do
      {:error, transition}
    else
      replacement_activity
      |> put_transition_application_provenance(
        "transition_activity_status",
        "status",
        transition
      )
      |> OrbitalDynamics.Activity.Normalize.normalize_activity()
      |> maybe_validate_transition_helper_selected_integrity(opts)
    end
  end

  @doc false
  def transition_activity_status(_activity, _status, _opts),
    do: raise(ArgumentError, "activity must be a map or an OrbitalDynamics.Activity struct")

  @doc """
  Returns a normalized timeline activity row with a safe lifecycle status transition.

  Raises when the transition would require operator review.
  """
  def transition_activity_status!(activity, status, opts \\ []) do
    case transition_activity_status(activity, status, opts) do
      {:ok, activity} ->
        activity

      {:error, transition} ->
        raise_transition_activity_status_error(transition)
    end
  end

  @doc """
  Builds the typed approval-status transition object for a source/replacement pair.
  """
  def approval_transition(source_activity, replacement_activity) do
    source_activity = OrbitalDynamics.Timeline.Rows.optional_activity_to_map(source_activity)

    replacement_activity =
      OrbitalDynamics.Timeline.Rows.optional_activity_to_map(replacement_activity)

    OrbitalDynamics.Activity.Lifecycle.TransitionPolicy.build(
      "approval_status",
      source_activity &&
        OrbitalDynamics.Activity.Lifecycle.row_approval_status(source_activity),
      replacement_activity &&
        OrbitalDynamics.Activity.Lifecycle.row_approval_status(replacement_activity)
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
    source_activity = OrbitalDynamics.Activity.Normalize.activity_to_map(activity)
    replacement_activity = Map.put(source_activity, "approval_status", approval_status)

    transition =
      source_activity
      |> OrbitalDynamics.Timeline.ActivityState.optional_activity_state_input(1)
      |> OrbitalDynamics.Timeline.ActivityState.activity_state_approval_transition(
        OrbitalDynamics.Timeline.ActivityState.optional_activity_state_input(
          replacement_activity,
          2
        )
      )

    if OrbitalDynamics.Timeline.Diff.transition_requires_operator_review?(transition) do
      {:error, transition}
    else
      replacement_activity
      |> put_transition_application_provenance(
        "transition_activity_approval_status",
        "approval_status",
        transition
      )
      |> OrbitalDynamics.Activity.Normalize.normalize_activity()
      |> maybe_validate_transition_helper_selected_integrity(opts)
    end
  end

  @doc false
  def transition_activity_approval_status(_activity, _approval_status, _opts),
    do: raise(ArgumentError, "activity must be a map or an OrbitalDynamics.Activity struct")

  @doc """
  Returns a normalized timeline activity row with a safe approval-status transition.

  Raises when the transition would require operator review.
  """
  def transition_activity_approval_status!(activity, approval_status, opts \\ []) do
    case transition_activity_approval_status(activity, approval_status, opts) do
      {:ok, activity} ->
        activity

      {:error, transition} ->
        raise_transition_activity_approval_status_error(transition)
    end
  end

  @doc """
  Applies a normalized lifecycle event to one timeline activity row.

  The helper is artifact state only: it uses `OrbitalDynamics.Activity` lifecycle
  event aliases to derive the replacement state, validates the resulting status
  and approval transitions with timeline review semantics, and does not mutate
  schedules, grant operator authority, or execute commands.
  """
  def apply_lifecycle_event(activity, event, opts \\ [])

  @doc false
  def apply_lifecycle_event(activity, event, opts) when is_map(activity) and is_list(opts) do
    source_activity = OrbitalDynamics.Activity.Normalize.activity_to_map(activity)
    replacement_activity = lifecycle_event_replacement_activity!(source_activity, event)

    source_state =
      OrbitalDynamics.Timeline.ActivityState.optional_activity_state_input(source_activity, 1)

    replacement_state =
      OrbitalDynamics.Timeline.ActivityState.optional_activity_state_input(
        replacement_activity,
        2
      )

    status_transition =
      OrbitalDynamics.Timeline.ActivityState.activity_state_status_transition(
        source_state,
        replacement_state
      )

    approval_transition =
      OrbitalDynamics.Timeline.ActivityState.activity_state_approval_transition(
        source_state,
        replacement_state
      )

    case lifecycle_event_review_transition(status_transition, approval_transition) do
      nil ->
        replacement_activity
        |> put_transition_application_provenance(
          "apply_lifecycle_event",
          lifecycle_event_provenance_field(status_transition, approval_transition),
          lifecycle_event_provenance_transition(status_transition, approval_transition)
        )
        |> OrbitalDynamics.Activity.Normalize.normalize_activity()
        |> maybe_validate_transition_helper_selected_integrity(opts)

      transition ->
        {:error, transition}
    end
  end

  @doc false
  def apply_lifecycle_event(_activity, _event, _opts),
    do: raise(ArgumentError, "activity must be a map or an OrbitalDynamics.Activity struct")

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
        raise_apply_lifecycle_event_error(transition)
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
    |> base_transition_decision(replacement_activity, opts)
    |> maybe_gate_single_transition_decision_integrity(
      source_activity,
      replacement_activity,
      opts
    )
  end

  defp base_transition_decision(source_activity, replacement_activity, opts) do
    OrbitalDynamics.Timeline.TransitionDecisionPolicy.build(
      source_activity,
      replacement_activity,
      opts,
      &OrbitalDynamics.Timeline.Diff.diff_report/3,
      &Encoding.compact_map/1
    )
  end

  @doc """
  Resolves one source/replacement activity pair into a safe artifact-only application plan.

  The result carries the transition decision plus the normalized activity that
  downstream repair/import code may keep or record without mutating schedules.
  Review-required transitions deliberately omit `selected_activity` unless the
  safe action is preserving an existing protected source activity.
  """
  def transition_application(source_activity, replacement_activity, opts \\ []) do
    decision = base_transition_decision(source_activity, replacement_activity, opts)
    source = transition_application_activity(source_activity, opts)
    replacement = transition_application_activity(replacement_activity, opts)

    decision
    |> Map.merge(
      transition_application_selection(
        Map.get(decision, "transition_decision"),
        source,
        replacement
      )
    )
    |> maybe_gate_single_transition_selected_activity(opts)
    |> Encoding.compact_map()
  end

  @doc """
  Builds a batch artifact-only application plan for a source and replacement timeline.

  The plan uses the same `diff_report/3` transition decisions, then selects only
  activities that are safe to carry forward without mutating an external
  schedule: unchanged source rows, recordable replacement rows, and protected
  source rows that must be preserved while a replacement waits for review.
  Review-only changes deliberately omit a selected activity.
  """
  def transition_application_report(transition_application_report)

  @doc false
  def transition_application_report(
        %{"schema_contract" => @transition_application_schema_contract} =
          transition_application_report
      ) do
    transition_application_report
  end

  @doc false
  def transition_application_report(
        %{schema_contract: @transition_application_schema_contract} =
          transition_application_report
      ) do
    Encoding.stringify_keys(transition_application_report)
  end

  @doc false
  def transition_application_report(_transition_application_report) do
    raise ArgumentError, "transition application report must be a map"
  end

  @doc false
  def transition_application_report(source_activities, replacement_activities, opts \\ [])

  @doc false
  def transition_application_report(source_activities, replacement_activities, opts)
      when is_list(source_activities) and is_list(replacement_activities) do
    diff_report =
      OrbitalDynamics.Timeline.Diff.diff_report(source_activities, replacement_activities, opts)

    source_by_timeline = normalized_activity_groups(source_activities, opts)
    replacement_by_timeline = normalized_activity_groups(replacement_activities, opts)

    applications =
      diff_report
      |> Map.get("rows", [])
      |> Enum.map(
        &transition_application_from_diff_row(&1, source_by_timeline, replacement_by_timeline)
      )

    selected_activities =
      applications
      |> Enum.map(&Map.get(&1, "selected_activity"))
      |> Enum.reject(&is_nil/1)
      |> annotate_transition_selected_activities(opts)

    applications =
      put_transition_selected_activity_integrity(applications, selected_activities)

    selected_integrity_issue_types =
      OrbitalDynamics.Timeline.Integrity.timeline_integrity_issue_types(selected_activities)

    %{
      "schema_contract" => @transition_application_schema_contract,
      "model" => "artifact_only_timeline_transition_application",
      "source" => diff_report["source"],
      "source_activity_count" => diff_report["source_activity_count"],
      "replacement_activity_count" => diff_report["replacement_activity_count"],
      "application_count" => length(applications),
      "selected_activity_count" => length(selected_activities),
      "review_required_count" =>
        Enum.count(applications, &(&1["requires_operator_review"] == true)),
      "preserved_source_count" =>
        Enum.count(
          applications,
          &(&1["application_status"] == "source_preserved_pending_review")
        ),
      "recorded_replacement_count" =>
        Enum.count(applications, &(&1["application_status"] == "replacement_recorded")),
      "withheld_review_count" =>
        Enum.count(applications, &(&1["application_status"] == "operator_review_required")),
      "application_status_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(applications, "application_status"),
      "transition_decision_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(applications, "transition_decision"),
      "required_operator_action_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(applications, "required_operator_action"),
      "status_transition_counts" =>
        OrbitalDynamics.Timeline.Diff.transition_counts(applications, "status_transition"),
      "approval_transition_counts" =>
        OrbitalDynamics.Timeline.Diff.transition_counts(applications, "approval_transition"),
      "status_transition_category_counts" =>
        OrbitalDynamics.Timeline.Diff.transition_category_counts(
          applications,
          "status_transition"
        ),
      "approval_transition_category_counts" =>
        OrbitalDynamics.Timeline.Diff.transition_category_counts(
          applications,
          "approval_transition"
        ),
      "selected_timeline_integrity_review_count" =>
        Enum.count(
          selected_activities,
          &OrbitalDynamics.Timeline.Rows.timeline_integrity_review?/1
        ),
      "selected_timeline_integrity_issue_count" =>
        OrbitalDynamics.Timeline.Rows.timeline_integrity_issue_count(selected_activities),
      "selected_timeline_integrity_issue_types" => selected_integrity_issue_types,
      "selected_activities" => selected_activities,
      "applications" => applications,
      "model_limits" => OrbitalDynamics.Timeline.Model.model_limits(),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_schedule_mutation",
        "selection" =>
          "only unchanged, recordable, or preserved protected activities are selected automatically",
        "review_gate" =>
          "review-required transitions withhold replacement selection until an operator decision",
        "selected_timeline_integrity" =>
          "selected activities are rechecked as their own artifact-only timeline subset because withheld review rows can remove dependencies",
        "selected_missing_dependency_validation" =>
          if(Keyword.get(opts, :validate_selected_dependencies?, true),
            do: "enabled",
            else: "disabled"
          )
      }
    }
    |> Encoding.compact_map()
    |> RevisionReplay.put_revision_evidence(
      source_activities,
      opts,
      &OrbitalDynamics.Activity.Normalize.normalize_activities/2
    )
  end

  @doc false
  def transition_application_report(_source_activities, _replacement_activities, _opts),
    do: raise(ArgumentError, "source and replacement activities must be lists")

  @doc """
  Purely reapplies a named transition batch to its named prior timeline revision.

  The replay report must contain the opt-in `timeline_revision.v1` evidence
  emitted by `transition_application_report/3` with `timeline_revision?: true`.
  A matching replay returns the deterministically rebuilt report. A different
  prior timeline returns inspectable `revision_conflict` evidence, while a
  changed transition batch returns `batch_conflict` evidence. This helper owns
  no store, lock, workflow, schedule mutation, or distributed concurrency
  guarantee.
  """
  def replay_transition_application_report(
        source_activities,
        replacement_activities,
        replay_report,
        opts \\ []
      ) do
    RevisionReplay.replay(
      source_activities,
      replacement_activities,
      replay_report,
      opts,
      &transition_application_report/3,
      &OrbitalDynamics.Activity.Normalize.normalize_activities/2
    )
  end

  @doc """
  Builds a compact artifact-only summary of a transition application report.

  This helper accepts either an existing
  `timeline_transition_application_report.v1` artifact or source/replacement
  activity lists. It returns the selected activity IDs, review-gated
  application rows, and row-derived counters without mutating schedules,
  approving work, or executing commands.
  """
  def transition_application_summary(
        %{"schema_contract" => @transition_application_summary_schema_contract} =
          transition_application_summary
      ) do
    transition_application_summary
  end

  @doc false
  def transition_application_summary(
        %{schema_contract: @transition_application_summary_schema_contract} =
          transition_application_summary
      ) do
    transition_application_summary
    |> Encoding.stringify_keys()
    |> transition_application_summary()
  end

  @doc false
  def transition_application_summary(%{} = transition_application_report) do
    report = Encoding.stringify_keys(transition_application_report)
    applications = report |> Map.get("applications", []) |> Enum.filter(&is_map/1)
    review_applications = Enum.filter(applications, &(&1["requires_operator_review"] == true))
    selected_activities = report |> Map.get("selected_activities", []) |> Enum.filter(&is_map/1)

    %{
      "schema_contract" => @transition_application_summary_schema_contract,
      "model" => "artifact_only_timeline_transition_application_summary",
      "validation_level" => "artifact_contract",
      "source_artifact_type" =>
        Map.get(report, "schema_contract", @transition_application_schema_contract),
      "source" => report["source"],
      "timeline_revision" => report["timeline_revision"],
      "source_activity_count" => report["source_activity_count"],
      "replacement_activity_count" => report["replacement_activity_count"],
      "application_count" => length(applications),
      "selected_activity_count" => length(selected_activities),
      "review_required_count" => length(review_applications),
      "preserved_source_count" =>
        Enum.count(applications, &(&1["application_status"] == "source_preserved_pending_review")),
      "recorded_replacement_count" =>
        Enum.count(applications, &(&1["application_status"] == "replacement_recorded")),
      "withheld_review_count" =>
        Enum.count(applications, &(&1["application_status"] == "operator_review_required")),
      "selected_timeline_integrity_review_count" =>
        Enum.count(
          selected_activities,
          &OrbitalDynamics.Timeline.Rows.timeline_integrity_review?/1
        ),
      "selected_timeline_integrity_issue_count" =>
        OrbitalDynamics.Timeline.Rows.timeline_integrity_issue_count(selected_activities),
      "selected_timeline_integrity_issue_types" =>
        OrbitalDynamics.Timeline.Integrity.timeline_integrity_issue_types(selected_activities),
      "application_status_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(applications, "application_status"),
      "transition_decision_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(applications, "transition_decision"),
      "required_operator_action_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(applications, "required_operator_action"),
      "status_transition_category_counts" =>
        OrbitalDynamics.Timeline.Diff.transition_category_counts(
          applications,
          "status_transition"
        ),
      "approval_transition_category_counts" =>
        OrbitalDynamics.Timeline.Diff.transition_category_counts(
          applications,
          "approval_transition"
        ),
      "selected_activity_ids" => Enum.map(selected_activities, & &1["activity_id"]),
      "selected_timeline_ids" =>
        selected_activities
        |> Enum.map(& &1["timeline_id"])
        |> OrbitalDynamics.Timeline.Rows.sorted_uniq(),
      "review_timeline_ids" =>
        application_timeline_ids(applications, &(&1["requires_operator_review"] == true)),
      "review_activity_ids" =>
        application_activity_ids(applications, &(&1["requires_operator_review"] == true)),
      "review_timeline_ids_by_required_operator_action" =>
        OrbitalDynamics.Timeline.Diff.timeline_ids_by(
          applications,
          & &1["required_operator_action"],
          &(&1["requires_operator_review"] == true)
        ),
      "review_timeline_ids_by_status_transition_category" =>
        OrbitalDynamics.Timeline.Diff.timeline_ids_by(
          applications,
          &get_in(&1, ["status_transition", "transition_category"]),
          &(&1["requires_operator_review"] == true)
        ),
      "review_timeline_ids_by_approval_transition_category" =>
        OrbitalDynamics.Timeline.Diff.timeline_ids_by(
          applications,
          &get_in(&1, ["approval_transition", "transition_category"]),
          &(&1["requires_operator_review"] == true)
        ),
      "preserved_source_timeline_ids" =>
        application_timeline_ids(
          applications,
          &(&1["transition_decision"] == "preserve_source" and
              &1["selected_activity_source"] == "source")
        ),
      "recorded_replacement_timeline_ids" =>
        application_timeline_ids(
          applications,
          &(&1["transition_decision"] == "record" and
              &1["selected_activity_source"] == "replacement")
        ),
      "withheld_review_timeline_ids" =>
        application_timeline_ids(
          applications,
          &(&1["application_status"] == "operator_review_required")
        ),
      "review_applications" => review_applications,
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_schedule_mutation",
        "selection" => "summary_reuses_timeline_transition_application_report",
        "operator_authority" => "not_granted_by_summary"
      },
      "model_limits" => OrbitalDynamics.Timeline.Model.model_limits()
    }
    |> Encoding.compact_map()
  end

  @doc false
  def transition_application_summary(source_activities, replacement_activities, opts \\ [])

  @doc false
  def transition_application_summary(source_activities, replacement_activities, opts)
      when is_list(source_activities) and is_list(replacement_activities) do
    source_activities
    |> transition_application_report(replacement_activities, opts)
    |> transition_application_summary()
  end

  @doc false
  def transition_application_summary(_source_activities, _replacement_activities, _opts),
    do: raise(ArgumentError, "source and replacement activities must be lists")

  @doc """
  Returns the normalized activities that a transition-application report selected as safe.

  This helper accepts either an existing `timeline_transition_application_report.v1`
  artifact or source/replacement activity lists. It exposes the artifact-only
  safe subset without selecting review-gated replacement rows.
  """
  def transition_selected_activities(%{} = transition_application_report) do
    transition_application_report
    |> Encoding.stringify_keys()
    |> Map.get("selected_activities", [])
    |> case do
      activities when is_list(activities) -> activities
      _other -> []
    end
    |> Enum.filter(&is_map/1)
  end

  @doc false
  def transition_selected_activities(source_activities, replacement_activities, opts \\ [])

  @doc false
  def transition_selected_activities(source_activities, replacement_activities, opts)
      when is_list(source_activities) and is_list(replacement_activities) do
    source_activities
    |> transition_application_report(replacement_activities, opts)
    |> transition_selected_activities()
  end

  @doc false
  def transition_selected_activities(_source_activities, _replacement_activities, _opts),
    do: raise(ArgumentError, "source and replacement activities must be lists")

  defp transition_application_activity(activity, opts) do
    OrbitalDynamics.Timeline.TransitionApplicationActivityPolicy.transition_application_activity(
      activity,
      opts,
      &OrbitalDynamics.Activity.Normalize.normalize_activity/2
    )
  end

  defp maybe_gate_single_transition_selected_activity(
         application,
         opts
       ) do
    OrbitalDynamics.Timeline.TransitionApplicationIntegrityPolicy.gate_single(
      application,
      opts,
      &annotate_transition_selected_activities/2,
      &maybe_gate_selected_activity_integrity/2
    )
  end

  defp maybe_validate_transition_helper_selected_integrity(activity, opts) do
    OrbitalDynamics.Timeline.TransitionHelperIntegrityPolicy.validate(
      activity,
      opts,
      &annotate_transition_selected_activities/2,
      &OrbitalDynamics.Timeline.Rows.timeline_integrity_review?/1,
      &selected_integrity_reason/1,
      &OrbitalDynamics.Activity.Normalize.list_value/2,
      &selected_integrity_context/1,
      &Encoding.compact_map/1
    )
  end

  defp raise_transition_activity_status_error(transition) do
    OrbitalDynamics.Timeline.TransitionHelperIntegrityPolicy.raise_status_error!(transition)
  end

  defp raise_transition_activity_approval_status_error(transition) do
    OrbitalDynamics.Timeline.TransitionHelperIntegrityPolicy.raise_approval_status_error!(
      transition
    )
  end

  defp raise_apply_lifecycle_event_error(transition) do
    OrbitalDynamics.Timeline.TransitionHelperIntegrityPolicy.raise_lifecycle_event_error!(
      transition
    )
  end

  defp maybe_gate_single_transition_decision_integrity(
         transition_decision,
         source_activity,
         replacement_activity,
         opts
       ) do
    OrbitalDynamics.Timeline.TransitionDecisionIntegrityPolicy.gate(
      transition_decision,
      source_activity,
      replacement_activity,
      opts,
      &transition_application_activity/2,
      &transition_application_selection/3,
      &annotate_transition_selected_activities/2,
      &OrbitalDynamics.Timeline.Rows.timeline_integrity_review?/1,
      &OrbitalDynamics.Activity.Normalize.list_value/2,
      &selected_integrity_reason/1,
      &selected_integrity_context/1,
      &Encoding.compact_map/1
    )
  end

  defp annotate_transition_selected_activities(selected_activities, opts) do
    validate_selected_dependencies? = Keyword.get(opts, :validate_selected_dependencies?, true)

    OrbitalDynamics.Activity.Normalize.annotate_timeline_integrity_rows(
      selected_activities,
      validate_selected_dependencies?
    )
  end

  defp put_transition_selected_activity_integrity(applications, selected_activities) do
    OrbitalDynamics.Timeline.TransitionApplicationIntegrityPolicy.put_batch(
      applications,
      selected_activities,
      &maybe_gate_selected_activity_integrity/2
    )
  end

  defp maybe_gate_selected_activity_integrity(application, selected_activity) do
    OrbitalDynamics.Timeline.SelectedIntegrityPolicy.gate_application(
      application,
      selected_activity,
      &OrbitalDynamics.Timeline.Rows.timeline_integrity_review?/1,
      &OrbitalDynamics.Activity.Normalize.list_value/2,
      &Encoding.compact_map/1
    )
  end

  defp selected_integrity_context(selected_activity) do
    OrbitalDynamics.Timeline.SelectedIntegrityPolicy.context(
      selected_activity,
      &OrbitalDynamics.Activity.Normalize.list_value/2
    )
  end

  defp selected_integrity_reason(issue_types) do
    OrbitalDynamics.Timeline.SelectedIntegrityPolicy.reason(issue_types)
  end

  defp transition_application_selection(decision, source, replacement) do
    OrbitalDynamics.Timeline.TransitionApplicationPolicy.selection(
      decision,
      source,
      replacement
    )
  end

  defp put_transition_application_provenance(activity, helper, field, transition) do
    OrbitalDynamics.Timeline.TransitionApplicationPolicy.put_provenance(
      activity,
      helper,
      field,
      transition,
      &Encoding.compact_map/1
    )
  end

  defp lifecycle_event_replacement_activity!(source_activity, event) do
    OrbitalDynamics.Activity.Lifecycle.EventPolicy.replacement_activity!(
      source_activity,
      event,
      &timeline_lifecycle_event!/1,
      &maybe_put_lifecycle_status_unless_preserved/2
    )
  end

  defp lifecycle_event_review_transition(status_transition, approval_transition) do
    OrbitalDynamics.Activity.Lifecycle.EventPolicy.review_transition(
      status_transition,
      approval_transition,
      &OrbitalDynamics.Timeline.Diff.transition_requires_operator_review?/1
    )
  end

  defp lifecycle_event_provenance_field(status_transition, approval_transition) do
    OrbitalDynamics.Activity.Lifecycle.EventPolicy.provenance_field(
      status_transition,
      approval_transition
    )
  end

  defp lifecycle_event_provenance_transition(status_transition, approval_transition) do
    OrbitalDynamics.Activity.Lifecycle.EventPolicy.provenance_transition(
      status_transition,
      approval_transition
    )
  end

  defp normalized_activity_groups(activities, opts) do
    OrbitalDynamics.Timeline.IdentityGroupingPolicy.normalized_activity_groups(
      activities,
      opts,
      &OrbitalDynamics.Activity.Normalize.normalize_activities/2
    )
  end

  defp transition_application_from_diff_row(row, source_by_timeline, replacement_by_timeline) do
    source = unique_timeline_activity(source_by_timeline, row["timeline_id"])
    replacement = unique_timeline_activity(replacement_by_timeline, row["timeline_id"])

    row
    |> Map.take([
      "id",
      "rank",
      "timeline_id",
      "diff_status",
      "transition_decision",
      "transition_decision_reason",
      "requires_operator_review",
      "required_operator_action",
      "reason",
      "operator_action_reason",
      "changed_fields",
      "status_transition",
      "approval_transition",
      "source_activity_id",
      "replacement_activity_id",
      "source_activity_type",
      "replacement_activity_type",
      "source_protection_decision",
      "replacement_protection_decision",
      "timeline_identity_collision",
      "duplicate_timeline_identity_scope",
      "source_duplicate_activity_count",
      "replacement_duplicate_activity_count",
      "source_duplicate_activity_ids",
      "replacement_duplicate_activity_ids",
      "source_duplicate_activities",
      "replacement_duplicate_activities"
    ])
    |> Map.merge(
      transition_application_selection(
        row["transition_decision"],
        source,
        replacement
      )
    )
    |> Map.put("source_timeline_diff", row)
    |> Encoding.compact_map()
  end

  defp unique_timeline_activity(groups, timeline_id) do
    OrbitalDynamics.Timeline.IdentityGroupingPolicy.unique_timeline_activity(groups, timeline_id)
  end

  defp timeline_lifecycle_event!(event),
    do: OrbitalDynamics.Activity.Lifecycle.event_string!(event)

  defp maybe_put_lifecycle_status_unless_preserved(activity, status),
    do: OrbitalDynamics.Activity.Lifecycle.put_status_unless_preserved(activity, status)
end
