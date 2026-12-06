defmodule OrbitalDynamics.Timeline.Diff do
  @moduledoc """
  Builds timeline diff reports, summaries and dependency-impact summaries between two timelines.
  """

  alias Orbital.Artifact.Encoding

  @diff_schema_contract OrbitalDynamics.Timeline.Model.diff_schema_contract()
  @diff_summary_schema_contract OrbitalDynamics.Timeline.Model.diff_summary_schema_contract()
  @dependency_impact_summary_schema_contract OrbitalDynamics.Timeline.Model.dependency_impact_summary_schema_contract()

  @doc """
  Builds a `timeline_diff_report.v1` from source and replacement activities.
  """
  def diff_report(timeline_diff_report)

  @doc false
  def diff_report(%{"schema_contract" => @diff_schema_contract} = timeline_diff_report) do
    timeline_diff_report
  end

  @doc false
  def diff_report(%{schema_contract: @diff_schema_contract} = timeline_diff_report) do
    Encoding.stringify_keys(timeline_diff_report)
  end

  @doc false
  def diff_report(_timeline_diff_report) do
    raise ArgumentError, "timeline diff report must be a map"
  end

  @doc false
  def diff_report(source_activities, replacement_activities, opts \\ [])

  @doc false
  def diff_report(source_activities, replacement_activities, opts)
      when is_list(source_activities) and is_list(replacement_activities) do
    source = opts |> Keyword.get(:source, "timeline.activities") |> to_string()
    validate_missing_dependencies? = Keyword.get(opts, :validate_missing_dependencies?, false)

    source_rows =
      source_activities
      |> Enum.with_index(1)
      |> Enum.map(&OrbitalDynamics.Timeline.Rows.activity_input_to_timeline_row/1)
      |> OrbitalDynamics.Activity.Normalize.annotate_timeline_integrity_rows(
        validate_missing_dependencies?
      )

    replacement_rows =
      replacement_activities
      |> Enum.with_index(1)
      |> Enum.map(&OrbitalDynamics.Timeline.Rows.activity_input_to_timeline_row/1)
      |> OrbitalDynamics.Activity.Normalize.annotate_timeline_integrity_rows(
        validate_missing_dependencies?
      )

    invalid_source_rows = OrbitalDynamics.Activity.Normalize.InputPolicy.invalid_rows(source_rows)

    invalid_replacement_rows =
      OrbitalDynamics.Activity.Normalize.InputPolicy.invalid_rows(replacement_rows)

    source_by_timeline =
      OrbitalDynamics.Timeline.Rows.rows_by_timeline_id(source_rows)

    replacement_by_timeline =
      OrbitalDynamics.Timeline.Rows.rows_by_timeline_id(replacement_rows)

    rows =
      (Map.keys(source_by_timeline) ++ Map.keys(replacement_by_timeline))
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.with_index(1)
      |> Enum.map(fn {timeline_id, rank} ->
        source_matches = Map.get(source_by_timeline, timeline_id, [])
        replacement_matches = Map.get(replacement_by_timeline, timeline_id, [])

        OrbitalDynamics.Timeline.DiffRow.build(
          timeline_id,
          rank,
          source_matches,
          replacement_matches
        )
      end)
      |> Enum.map(&OrbitalDynamics.Timeline.DiffRow.put_transition_decision/1)

    %{
      "schema_contract" => @diff_schema_contract,
      "model" => "timeline_identity_activity_diff",
      "source" => source,
      "source_activity_count" => length(source_rows),
      "replacement_activity_count" => length(replacement_rows),
      "valid_source_activity_count" => length(source_rows) - length(invalid_source_rows),
      "valid_replacement_activity_count" =>
        length(replacement_rows) - length(invalid_replacement_rows),
      "invalid_source_activity_input_count" => length(invalid_source_rows),
      "invalid_replacement_activity_input_count" => length(invalid_replacement_rows),
      "invalid_source_activity_input_ids" => Enum.map(invalid_source_rows, & &1["activity_id"]),
      "invalid_replacement_activity_input_ids" =>
        Enum.map(invalid_replacement_rows, & &1["activity_id"]),
      "row_count" => length(rows),
      "added_count" => Enum.count(rows, &(&1["diff_status"] == "added")),
      "removed_count" => Enum.count(rows, &(&1["diff_status"] == "removed")),
      "changed_count" => Enum.count(rows, &(&1["diff_status"] == "changed")),
      "unchanged_count" => Enum.count(rows, &(&1["diff_status"] == "unchanged")),
      "diff_status_counts" => OrbitalDynamics.Timeline.Rows.count_by(rows, "diff_status"),
      "required_operator_action_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(rows, "required_operator_action"),
      "transition_decision_counts" =>
        OrbitalDynamics.Timeline.Rows.count_by(rows, "transition_decision"),
      "changed_field_counts" => OrbitalDynamics.Timeline.Rows.changed_field_counts(rows),
      "status_transition_counts" =>
        OrbitalDynamics.Timeline.Rows.transition_counts(rows, "status_transition"),
      "approval_transition_counts" =>
        OrbitalDynamics.Timeline.Rows.transition_counts(rows, "approval_transition"),
      "status_transition_category_counts" =>
        OrbitalDynamics.Timeline.Rows.transition_category_counts(
          rows,
          "status_transition"
        ),
      "approval_transition_category_counts" =>
        OrbitalDynamics.Timeline.Rows.transition_category_counts(
          rows,
          "approval_transition"
        ),
      "duplicate_timeline_identity_count" =>
        Enum.count(rows, & &1["timeline_identity_collision"]),
      "duplicate_source_timeline_identity_count" =>
        OrbitalDynamics.Timeline.Rows.duplicate_group_count(source_by_timeline),
      "duplicate_replacement_timeline_identity_count" =>
        OrbitalDynamics.Timeline.Rows.duplicate_group_count(replacement_by_timeline),
      "review_required_count" => Enum.count(rows, & &1["requires_operator_review"]),
      "model_limits" => OrbitalDynamics.Timeline.Model.model_limits(),
      "rows" => rows,
      "assumptions" => %{
        "identity_match" => "timeline_id derived from persistent metadata or activity context",
        "comparison" =>
          "activity identity, timing, status, approval, lock, contact, execution uncertainty, lineage, and typed status transitions",
        "duplicate_timeline_identity" =>
          "duplicate timeline identities are preserved as operator-review collision rows",
        "invalid_activity_input" =>
          "source and replacement inputs missing stable identity or activity type are preserved as reviewable diff rows",
        "timeline_integrity" =>
          "source and replacement dependency/exclusivity integrity issues are preserved as reviewable diff rows",
        "missing_dependency_validation" =>
          if(validate_missing_dependencies?, do: "enabled", else: "disabled"),
        "execution_boundary" => "artifact_only_no_schedule_mutation"
      }
    }
  end

  @doc false
  def diff_report(_source_activities, _replacement_activities, _opts),
    do: raise(ArgumentError, "source and replacement activities must be lists")

  @doc """
  Builds a compact artifact-only summary of a timeline diff report.

  This helper accepts either an existing `timeline_diff_report.v1` artifact or
  source/replacement activity lists. It returns row-derived counters and
  review-required diff rows without mutating schedules, approving work, or
  executing commands.
  """
  def diff_summary(%{"schema_contract" => @diff_summary_schema_contract} = timeline_diff_summary) do
    timeline_diff_summary
  end

  @doc false
  def diff_summary(%{schema_contract: @diff_summary_schema_contract} = timeline_diff_summary) do
    timeline_diff_summary
    |> Encoding.stringify_keys()
    |> diff_summary()
  end

  @doc false
  def diff_summary(%{} = timeline_diff_report) do
    report = Encoding.stringify_keys(timeline_diff_report)
    rows = report |> Map.get("rows", []) |> Enum.filter(&is_map/1)
    review_rows = Enum.filter(rows, &(&1["requires_operator_review"] == true))

    %{
      "schema_contract" => @diff_summary_schema_contract,
      "model" => "artifact_only_timeline_diff_summary",
      "validation_level" => "artifact_contract",
      "source_artifact_type" => Map.get(report, "schema_contract", @diff_schema_contract),
      "source" => report["source"],
      "source_activity_count" => report["source_activity_count"],
      "replacement_activity_count" => report["replacement_activity_count"],
      "row_count" => report["row_count"] || length(rows),
      "added_count" => report["added_count"],
      "removed_count" => report["removed_count"],
      "changed_count" => report["changed_count"],
      "unchanged_count" => report["unchanged_count"],
      "review_required_count" => report["review_required_count"] || length(review_rows),
      "duplicate_timeline_identity_count" => report["duplicate_timeline_identity_count"],
      "invalid_source_activity_input_count" => report["invalid_source_activity_input_count"],
      "invalid_replacement_activity_input_count" =>
        report["invalid_replacement_activity_input_count"],
      "diff_status_counts" => report["diff_status_counts"] || %{},
      "transition_decision_counts" => report["transition_decision_counts"] || %{},
      "required_operator_action_counts" => report["required_operator_action_counts"] || %{},
      "changed_field_counts" => report["changed_field_counts"] || %{},
      "status_transition_category_counts" => report["status_transition_category_counts"] || %{},
      "approval_transition_category_counts" =>
        report["approval_transition_category_counts"] || %{},
      "added_timeline_ids" =>
        OrbitalDynamics.Timeline.IntegrityIdGroupingPolicy.timeline_diff_status_ids(rows, "added"),
      "removed_timeline_ids" =>
        OrbitalDynamics.Timeline.IntegrityIdGroupingPolicy.timeline_diff_status_ids(
          rows,
          "removed"
        ),
      "changed_timeline_ids" =>
        OrbitalDynamics.Timeline.IntegrityIdGroupingPolicy.timeline_diff_status_ids(
          rows,
          "changed"
        ),
      "unchanged_timeline_ids" =>
        OrbitalDynamics.Timeline.IntegrityIdGroupingPolicy.timeline_diff_status_ids(
          rows,
          "unchanged"
        ),
      "duplicate_timeline_identity_ids" =>
        rows
        |> Enum.filter(&(&1["timeline_identity_collision"] == true))
        |> OrbitalDynamics.Timeline.IntegrityIdGroupingPolicy.timeline_row_ids("timeline_id"),
      "invalid_source_activity_input_ids" => report["invalid_source_activity_input_ids"] || [],
      "invalid_replacement_activity_input_ids" =>
        report["invalid_replacement_activity_input_ids"] || [],
      "review_timeline_ids" =>
        OrbitalDynamics.Timeline.IntegrityIdGroupingPolicy.timeline_row_ids(
          review_rows,
          "timeline_id"
        ),
      "review_timeline_ids_by_required_operator_action" =>
        timeline_ids_by(
          review_rows,
          & &1["required_operator_action"],
          &(&1["requires_operator_review"] == true)
        ),
      "review_timeline_ids_by_status_transition_category" =>
        timeline_ids_by(
          review_rows,
          &get_in(&1, ["status_transition", "transition_category"]),
          &(&1["requires_operator_review"] == true)
        ),
      "review_timeline_ids_by_approval_transition_category" =>
        timeline_ids_by(
          review_rows,
          &get_in(&1, ["approval_transition", "transition_category"]),
          &(&1["requires_operator_review"] == true)
        ),
      "timeline_ids_by_changed_field" =>
        timeline_ids_by_each(
          rows,
          &OrbitalDynamics.Activity.Normalize.list_value(&1, "changed_fields"),
          &(OrbitalDynamics.Activity.Normalize.list_value(&1, "changed_fields") != [])
        ),
      "review_rows" => review_rows,
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_schedule_mutation",
        "source" => "timeline_diff_report.v1",
        "operator_authority" => "not_granted_by_summary"
      },
      "model_limits" => OrbitalDynamics.Timeline.Model.model_limits()
    }
    |> Encoding.compact_map()
  end

  @doc false
  def diff_summary(source_activities, replacement_activities, opts \\ [])

  @doc false
  def diff_summary(source_activities, replacement_activities, opts)
      when is_list(source_activities) and is_list(replacement_activities) do
    source_activities
    |> diff_report(replacement_activities, opts)
    |> diff_summary()
  end

  @doc false
  def diff_summary(_source_activities, _replacement_activities, _opts),
    do: raise(ArgumentError, "source and replacement activities must be lists")

  @doc """
  Summarizes downstream dependency impact from changed or removed source work.

  The helper derives its impacted source identities from `diff_report/3` and
  then identifies normalized source/replacement activities whose dependency or
  exclusivity lists still point at those changed or removed identities. It does
  not mutate schedules, approve work, or execute commands.
  """
  def dependency_impact_summary(source_activities, replacement_activities, opts \\ [])

  @doc false
  def dependency_impact_summary(source_activities, replacement_activities, opts)
      when is_list(source_activities) and is_list(replacement_activities) do
    diff_report = diff_report(source_activities, replacement_activities, opts)
    source_rows = OrbitalDynamics.Activity.Normalize.normalize_activities(source_activities, opts)

    replacement_rows =
      OrbitalDynamics.Activity.Normalize.normalize_activities(replacement_activities, opts)

    build(
      diff_report,
      source_rows,
      replacement_rows,
      @dependency_impact_summary_schema_contract,
      OrbitalDynamics.Timeline.Model.model_limits()
    )
  end

  @doc false
  def dependency_impact_summary(_source_activities, _replacement_activities, _opts),
    do: raise(ArgumentError, "source and replacement activities must be lists")

  @doc false
  def timeline_ids_by(rows, key_fun, predicate) when is_list(rows) do
    OrbitalDynamics.Timeline.Rows.timeline_ids_by(
      rows,
      key_fun,
      predicate
    )
  end

  defp timeline_ids_by_each(rows, values_fun, predicate) when is_list(rows) do
    OrbitalDynamics.Timeline.Rows.timeline_ids_by_each(
      rows,
      values_fun,
      predicate
    )
  end

  @doc """
  Builds a stable source-to-replacement timeline link for repair and diff rows.
  """
  def timeline_link(source_activity, replacement_activity) do
    source_link = timeline_link_side("source", source_activity)
    replacement_link = timeline_link_side("replacement", replacement_activity)

    Map.merge(source_link, replacement_link)
  end

  defp timeline_link_side(prefix, activity) do
    case OrbitalDynamics.Activity.Normalize.activity_input_to_map(activity, 1) do
      {:ok, activity} ->
        activity = OrbitalDynamics.Activity.Normalize.activity_to_map(activity)

        %{
          "#{prefix}_timeline_id" =>
            OrbitalDynamics.Activity.Normalize.activity_timeline_id(activity),
          "#{prefix}_activity_id" => OrbitalDynamics.Activity.Normalize.activity_id(activity)
        }

      {:error, row} ->
        %{
          "#{prefix}_timeline_id" => row["timeline_id"],
          "#{prefix}_activity_id" => row["activity_id"],
          "#{prefix}_invalid_activity_input" => true,
          "#{prefix}_invalid_activity_input_reason" => row["invalid_activity_input_reason"],
          "#{prefix}_activity" => row["source_activity"],
          "#{prefix}_timeline_identity" => row["timeline_identity"]
        }
        |> Encoding.compact_map()
    end
  end

  defp build(scope, rows, impacted) do
    rows
    |> Enum.flat_map(fn row ->
      activity_impacts =
        intersection(
          OrbitalDynamics.Timeline.Rows.list_value(row, "dependency_activity_ids"),
          impacted.activity_ids
        )

      timeline_impacts =
        intersection(
          OrbitalDynamics.Timeline.Rows.list_value(row, "dependency_timeline_ids"),
          impacted.timeline_ids
        )

      exclusive_activity_impacts =
        intersection(
          OrbitalDynamics.Timeline.Rows.list_value(row, "exclusive_with_activity_ids"),
          impacted.activity_ids
        )

      exclusive_timeline_impacts =
        intersection(
          OrbitalDynamics.Timeline.Rows.list_value(row, "exclusive_with_timeline_ids"),
          impacted.timeline_ids
        )

      if dependency_impact_row?(
           row,
           activity_impacts,
           timeline_impacts,
           exclusive_activity_impacts,
           exclusive_timeline_impacts,
           impacted
         ) do
        [
          %{
            "id" => dependency_impact_row_id(scope, row),
            "scope" => scope,
            "dependency_impact_status" => "review_required",
            "required_operator_action" => "review_timeline_integrity",
            "operator_action_reason" =>
              dependency_impact_operator_action_reason(
                activity_impacts,
                timeline_impacts,
                exclusive_activity_impacts,
                exclusive_timeline_impacts
              ),
            "activity_id" => row["activity_id"],
            "timeline_id" => row["timeline_id"],
            "activity_type" => row["activity_type"],
            "status" => row["status"],
            "approval_status" => row["approval_status"],
            "dependency_activity_ids" =>
              OrbitalDynamics.Timeline.Rows.list_value(row, "dependency_activity_ids"),
            "dependency_timeline_ids" =>
              OrbitalDynamics.Timeline.Rows.list_value(row, "dependency_timeline_ids"),
            "exclusive_with_activity_ids" =>
              OrbitalDynamics.Timeline.Rows.list_value(row, "exclusive_with_activity_ids"),
            "exclusive_with_timeline_ids" =>
              OrbitalDynamics.Timeline.Rows.list_value(row, "exclusive_with_timeline_ids"),
            "impacted_dependency_activity_ids" => activity_impacts,
            "impacted_dependency_timeline_ids" => timeline_impacts,
            "impacted_exclusive_with_activity_ids" => exclusive_activity_impacts,
            "impacted_exclusive_with_timeline_ids" => exclusive_timeline_impacts
          }
          |> Encoding.compact_map()
        ]
      else
        []
      end
    end)
  end

  defp dependency_impact_row?(
         row,
         activity_impacts,
         timeline_impacts,
         exclusive_activity_impacts,
         exclusive_timeline_impacts,
         impacted
       ) do
    (activity_impacts != [] or timeline_impacts != [] or exclusive_activity_impacts != [] or
       exclusive_timeline_impacts != []) and
      row["activity_id"] not in impacted.activity_ids and
      row["timeline_id"] not in impacted.timeline_ids
  end

  defp dependency_impact_operator_action_reason(
         activity_impacts,
         timeline_impacts,
         exclusive_activity_impacts,
         exclusive_timeline_impacts
       ) do
    dependency? = activity_impacts != [] or timeline_impacts != []
    exclusivity? = exclusive_activity_impacts != [] or exclusive_timeline_impacts != []

    case {dependency?, exclusivity?} do
      {true, true} -> "dependency_and_exclusivity_changed_or_removed_source_activity"
      {true, false} -> "dependency_changed_or_removed_source_activity"
      {false, true} -> "exclusivity_changed_or_removed_source_activity"
      {false, false} -> "dependency_changed_or_removed_source_activity"
    end
  end

  defp dependency_impact_row_id(scope, row) do
    row_id = row["timeline_id"] || row["activity_id"] || "unknown"
    "dependency_impact:#{scope}:#{row_id}"
  end

  defp intersection(left, right) do
    right = MapSet.new(right)

    left
    |> Enum.filter(&MapSet.member?(right, &1))
    |> OrbitalDynamics.Timeline.Rows.sorted_uniq()
  end

  defp build(
         diff_report,
         source_rows,
         replacement_rows,
         schema_contract,
         model_limits
       ) do
    impacted = source_identities(diff_report)

    impact_rows =
      build(
        "source",
        source_rows,
        impacted
      ) ++
        build(
          "replacement",
          replacement_rows,
          impacted
        )

    %{
      "schema_contract" => schema_contract,
      "model" => "artifact_only_timeline_dependency_impact_summary",
      "validation_level" => "artifact_contract",
      "source" => "timeline_diff_report.v1",
      "source_activity_count" => diff_report["source_activity_count"],
      "replacement_activity_count" => diff_report["replacement_activity_count"],
      "changed_source_activity_count" => length(impacted.activity_ids),
      "changed_source_timeline_count" => length(impacted.timeline_ids),
      "dependency_impact_status" => if(impact_rows == [], do: "clear", else: "review_required"),
      "dependent_activity_count" => length(impact_rows),
      "source_dependent_activity_count" => Enum.count(impact_rows, &(&1["scope"] == "source")),
      "replacement_dependent_activity_count" =>
        Enum.count(impact_rows, &(&1["scope"] == "replacement")),
      "impacted_source_activity_ids" => impacted.activity_ids,
      "impacted_source_timeline_ids" => impacted.timeline_ids,
      "dependent_activity_ids" =>
        impact_rows
        |> Enum.map(& &1["activity_id"])
        |> OrbitalDynamics.Timeline.Rows.sorted_uniq(),
      "dependent_timeline_ids" =>
        impact_rows
        |> Enum.map(& &1["timeline_id"])
        |> OrbitalDynamics.Timeline.Rows.sorted_uniq(),
      "source_dependent_activity_ids" =>
        scope_ids(
          impact_rows,
          "source",
          "activity_id"
        ),
      "source_dependent_timeline_ids" =>
        scope_ids(
          impact_rows,
          "source",
          "timeline_id"
        ),
      "replacement_dependent_activity_ids" =>
        scope_ids(
          impact_rows,
          "replacement",
          "activity_id"
        ),
      "replacement_dependent_timeline_ids" =>
        scope_ids(
          impact_rows,
          "replacement",
          "timeline_id"
        ),
      "impacted_dependency_activity_ids" =>
        row_ids(
          impact_rows,
          "impacted_dependency_activity_ids"
        ),
      "impacted_dependency_timeline_ids" =>
        row_ids(
          impact_rows,
          "impacted_dependency_timeline_ids"
        ),
      "impacted_exclusive_with_activity_ids" =>
        row_ids(
          impact_rows,
          "impacted_exclusive_with_activity_ids"
        ),
      "impacted_exclusive_with_timeline_ids" =>
        row_ids(
          impact_rows,
          "impacted_exclusive_with_timeline_ids"
        ),
      "dependency_impact_rows" => impact_rows,
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_schedule_mutation",
        "source" => "timeline_diff_report.v1",
        "operator_authority" => "not_granted_by_summary"
      },
      "model_limits" => model_limits
    }
  end

  defp source_identities(diff_report) do
    rows =
      diff_report
      |> Map.get("rows", [])
      |> Enum.filter(&(&1["diff_status"] in ["changed", "removed"]))

    %{
      activity_ids:
        rows
        |> Enum.flat_map(fn row ->
          [
            row["source_activity_id"]
            | OrbitalDynamics.Timeline.Rows.list_value(row, "source_duplicate_activity_ids")
          ]
        end)
        |> OrbitalDynamics.Timeline.Rows.sorted_uniq(),
      timeline_ids:
        rows
        |> Enum.map(& &1["timeline_id"])
        |> OrbitalDynamics.Timeline.Rows.sorted_uniq()
    }
  end

  defp scope_ids(rows, scope, field) do
    rows
    |> Enum.filter(&(&1["scope"] == scope))
    |> Enum.map(& &1[field])
    |> OrbitalDynamics.Timeline.Rows.sorted_uniq()
  end

  defp row_ids(rows, field) do
    rows
    |> Enum.flat_map(&OrbitalDynamics.Timeline.Rows.list_value(&1, field))
    |> OrbitalDynamics.Timeline.Rows.sorted_uniq()
  end
end
