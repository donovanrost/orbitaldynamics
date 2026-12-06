defmodule OrbitalDynamics.Timeline.TransitionApplication do
  @moduledoc """
  Builds transition application reports and summaries over source and replacement timelines.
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
  Resolves one source/replacement activity pair into a safe artifact-only application plan.

  The result carries the transition decision plus the normalized activity that
  downstream repair/import code may keep or record without mutating schedules.
  Review-required transitions deliberately omit `selected_activity` unless the
  safe action is preserving an existing protected source activity.
  """
  def transition_application(source_activity, replacement_activity, opts \\ []) do
    decision =
      OrbitalDynamics.Timeline.Transition.build(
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

  @doc false
  def transition_application_activity(nil, _opts), do: nil

  @doc false
  def transition_application_activity(activity, opts) do
    OrbitalDynamics.Activity.Normalize.normalize_activity(activity, opts)
  end

  @doc false
  def maybe_preserve_transition_application_provenance(row, activity) do
    case Map.get(activity, "transition_application_provenance") do
      %{} = provenance -> Map.put(row, "transition_application_provenance", provenance)
      _other -> row
    end
  end

  @doc false
  def selection("preserve_source", source, _replacement) when is_map(source) do
    %{
      "application_status" => "source_preserved_pending_review",
      "selected_activity_source" => "source",
      "selected_activity" => source
    }
    |> maybe_put_selected_provenance(source)
  end

  @doc false
  def selection("record", _source, replacement) when is_map(replacement) do
    %{
      "application_status" => "replacement_recorded",
      "selected_activity_source" => "replacement",
      "selected_activity" => replacement
    }
    |> maybe_put_selected_provenance(replacement)
  end

  @doc false
  def selection("none", source, _replacement) when is_map(source) do
    %{
      "application_status" => "source_unchanged",
      "selected_activity_source" => "source",
      "selected_activity" => source
    }
    |> maybe_put_selected_provenance(source)
  end

  @doc false
  def selection("none", _source, replacement) when is_map(replacement) do
    %{
      "application_status" => "replacement_unchanged",
      "selected_activity_source" => "replacement",
      "selected_activity" => replacement
    }
    |> maybe_put_selected_provenance(replacement)
  end

  @doc false
  def selection("none", _source, _replacement) do
    %{"application_status" => "no_activity"}
  end

  @doc false
  def selection("review", _source, _replacement) do
    %{"application_status" => "operator_review_required"}
  end

  @doc false
  def selection(_decision, _source, _replacement) do
    %{"application_status" => "operator_review_required"}
  end

  defp maybe_put_selected_provenance(application, selected_activity) do
    case Map.get(selected_activity, "transition_application_provenance") do
      %{} = provenance -> Map.put(application, "transition_application_provenance", provenance)
      _other -> application
    end
  end
end
