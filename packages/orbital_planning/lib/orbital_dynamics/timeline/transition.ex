defmodule OrbitalDynamics.Timeline.Transition do
  @moduledoc """
  Computes lifecycle transitions and applies transition decisions to activities.
  """

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.Timeline.RevisionReplay

  @transition_application_schema_contract OrbitalDynamics.Timeline.Model.transition_application_schema_contract()
  @transition_application_summary_schema_contract OrbitalDynamics.Timeline.Model.transition_application_summary_schema_contract()

  defp application_timeline_ids(applications, predicate) when is_list(applications) do
    OrbitalDynamics.Timeline.Rows.application_timeline_ids(
      applications,
      predicate
    )
  end

  defp application_activity_ids(applications, predicate) when is_list(applications) do
    OrbitalDynamics.Timeline.Rows.application_activity_ids(
      applications,
      predicate
    )
  end

  @doc """
  Builds the status and approval transition objects for a source/replacement pair.
  """
  def activity_transition(source_activity, replacement_activity) do
    source_activity =
      OrbitalDynamics.Activity.Normalize.OptionalInputPolicy.convert(source_activity)

    replacement_activity =
      OrbitalDynamics.Activity.Normalize.OptionalInputPolicy.convert(replacement_activity)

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
      OrbitalDynamics.Activity.Normalize.OptionalInputPolicy.convert(source_activity)

    replacement_activity =
      OrbitalDynamics.Activity.Normalize.OptionalInputPolicy.convert(replacement_activity)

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
      |> OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.optional_input(1)
      |> OrbitalDynamics.Timeline.ActivityState.activity_state_status_transition(
        OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.optional_input(
          replacement_activity,
          2
        )
      )

    if OrbitalDynamics.Activity.Lifecycle.TransitionReviewPolicy.requires_operator_review?(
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
      |> OrbitalDynamics.Activity.Normalize.normalize_activity()
      |> OrbitalDynamics.Timeline.TransitionIntegrity.validate(opts)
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
        OrbitalDynamics.Timeline.TransitionIntegrity.raise_status_error!(transition)
    end
  end

  @doc """
  Builds the typed approval-status transition object for a source/replacement pair.
  """
  def approval_transition(source_activity, replacement_activity) do
    source_activity =
      OrbitalDynamics.Activity.Normalize.OptionalInputPolicy.convert(source_activity)

    replacement_activity =
      OrbitalDynamics.Activity.Normalize.OptionalInputPolicy.convert(replacement_activity)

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
      |> OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.optional_input(1)
      |> OrbitalDynamics.Timeline.ActivityState.activity_state_approval_transition(
        OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.optional_input(
          replacement_activity,
          2
        )
      )

    if OrbitalDynamics.Activity.Lifecycle.TransitionReviewPolicy.requires_operator_review?(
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
      |> OrbitalDynamics.Activity.Normalize.normalize_activity()
      |> OrbitalDynamics.Timeline.TransitionIntegrity.validate(opts)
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
        OrbitalDynamics.Timeline.TransitionIntegrity.raise_approval_status_error!(transition)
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

    replacement_activity =
      OrbitalDynamics.Activity.Lifecycle.EventPolicy.replacement_activity!(source_activity, event)

    source_state =
      OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.optional_input(
        source_activity,
        1
      )

    replacement_state =
      OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.optional_input(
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

    case OrbitalDynamics.Activity.Lifecycle.EventPolicy.review_transition(
           status_transition,
           approval_transition
         ) do
      nil ->
        replacement_activity
        |> put_provenance(
          "apply_lifecycle_event",
          OrbitalDynamics.Activity.Lifecycle.EventPolicy.provenance_field(
            status_transition,
            approval_transition
          ),
          OrbitalDynamics.Activity.Lifecycle.EventPolicy.provenance_transition(
            status_transition,
            approval_transition
          )
        )
        |> OrbitalDynamics.Activity.Normalize.normalize_activity()
        |> OrbitalDynamics.Timeline.TransitionIntegrity.validate(opts)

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
        OrbitalDynamics.Timeline.TransitionIntegrity.raise_lifecycle_event_error!(transition)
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
    |> OrbitalDynamics.Timeline.TransitionIntegrity.gate(
      source_activity,
      replacement_activity,
      opts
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
    decision =
      build(
        source_activity,
        replacement_activity,
        opts
      )

    source =
      transition_application_activity(
        source_activity,
        opts
      )

    replacement =
      transition_application_activity(
        replacement_activity,
        opts
      )

    decision
    |> Map.merge(
      selection(
        Map.get(decision, "transition_decision"),
        source,
        replacement
      )
    )
    |> OrbitalDynamics.Timeline.TransitionIntegrity.gate_single(opts)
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

    source_by_timeline =
      OrbitalDynamics.Timeline.Rows.normalized_activity_groups(
        source_activities,
        opts
      )

    replacement_by_timeline =
      OrbitalDynamics.Timeline.Rows.normalized_activity_groups(
        replacement_activities,
        opts
      )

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
      OrbitalDynamics.Timeline.TransitionIntegrity.put_batch(
        applications,
        selected_activities
      )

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
        OrbitalDynamics.Timeline.Rows.count_by(
          applications,
          "required_operator_action"
        ),
      "status_transition_counts" =>
        OrbitalDynamics.Timeline.Rows.transition_counts(
          applications,
          "status_transition"
        ),
      "approval_transition_counts" =>
        OrbitalDynamics.Timeline.Rows.transition_counts(
          applications,
          "approval_transition"
        ),
      "status_transition_category_counts" =>
        OrbitalDynamics.Timeline.Rows.transition_category_counts(
          applications,
          "status_transition"
        ),
      "approval_transition_category_counts" =>
        OrbitalDynamics.Timeline.Rows.transition_category_counts(
          applications,
          "approval_transition"
        ),
      "selected_timeline_integrity_review_count" =>
        Enum.count(
          selected_activities,
          &OrbitalDynamics.Timeline.Rows.integrity_review?/1
        ),
      "selected_timeline_integrity_issue_count" =>
        OrbitalDynamics.Timeline.Integrity.timeline_integrity_issue_count(selected_activities),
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
      opts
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
      opts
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
          &OrbitalDynamics.Timeline.Rows.integrity_review?/1
        ),
      "selected_timeline_integrity_issue_count" =>
        OrbitalDynamics.Timeline.Integrity.timeline_integrity_issue_count(selected_activities),
      "selected_timeline_integrity_issue_types" =>
        OrbitalDynamics.Timeline.Integrity.timeline_integrity_issue_types(selected_activities),
      "application_status_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(applications, "application_status"),
      "transition_decision_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(applications, "transition_decision"),
      "required_operator_action_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(
          applications,
          "required_operator_action"
        ),
      "status_transition_category_counts" =>
        OrbitalDynamics.Timeline.Rows.transition_category_counts(
          applications,
          "status_transition"
        ),
      "approval_transition_category_counts" =>
        OrbitalDynamics.Timeline.Rows.transition_category_counts(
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

  @doc false
  def annotate_transition_selected_activities(selected_activities, opts) do
    validate_selected_dependencies? = Keyword.get(opts, :validate_selected_dependencies?, true)

    OrbitalDynamics.Activity.Normalize.annotate_timeline_integrity_rows(
      selected_activities,
      validate_selected_dependencies?
    )
  end

  defp transition_application_from_diff_row(row, source_by_timeline, replacement_by_timeline) do
    source =
      OrbitalDynamics.Timeline.Rows.unique_timeline_activity(
        source_by_timeline,
        row["timeline_id"]
      )

    replacement =
      OrbitalDynamics.Timeline.Rows.unique_timeline_activity(
        replacement_by_timeline,
        row["timeline_id"]
      )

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
      selection(
        row["transition_decision"],
        source,
        replacement
      )
    )
    |> Map.put("source_timeline_diff", row)
    |> Encoding.compact_map()
  end

  def transition_application_activity(nil, _opts), do: nil

  def transition_application_activity(activity, opts) do
    OrbitalDynamics.Activity.Normalize.normalize_activity(activity, opts)
  end

  def maybe_preserve_transition_application_provenance(row, activity) do
    case Map.get(activity, "transition_application_provenance") do
      %{} = provenance -> Map.put(row, "transition_application_provenance", provenance)
      _other -> row
    end
  end

  def selection("preserve_source", source, _replacement) when is_map(source) do
    %{
      "application_status" => "source_preserved_pending_review",
      "selected_activity_source" => "source",
      "selected_activity" => source
    }
    |> maybe_put_selected_provenance(source)
  end

  def selection("record", _source, replacement) when is_map(replacement) do
    %{
      "application_status" => "replacement_recorded",
      "selected_activity_source" => "replacement",
      "selected_activity" => replacement
    }
    |> maybe_put_selected_provenance(replacement)
  end

  def selection("none", source, _replacement) when is_map(source) do
    %{
      "application_status" => "source_unchanged",
      "selected_activity_source" => "source",
      "selected_activity" => source
    }
    |> maybe_put_selected_provenance(source)
  end

  def selection("none", _source, replacement) when is_map(replacement) do
    %{
      "application_status" => "replacement_unchanged",
      "selected_activity_source" => "replacement",
      "selected_activity" => replacement
    }
    |> maybe_put_selected_provenance(replacement)
  end

  def selection("none", _source, _replacement) do
    %{"application_status" => "no_activity"}
  end

  def selection("review", _source, _replacement) do
    %{"application_status" => "operator_review_required"}
  end

  def selection(_decision, _source, _replacement) do
    %{"application_status" => "operator_review_required"}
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

  defp maybe_put_selected_provenance(application, selected_activity) do
    case Map.get(selected_activity, "transition_application_provenance") do
      %{} = provenance -> Map.put(application, "transition_application_provenance", provenance)
      _other -> application
    end
  end

  defp build(source_activity, replacement_activity, opts) do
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
    OrbitalDynamics.Timeline.Diff.diff_report(source_activities, replacement_activities, opts)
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
