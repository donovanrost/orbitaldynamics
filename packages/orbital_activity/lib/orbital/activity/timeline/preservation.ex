defmodule Orbital.Activity.Timeline.Preservation do
  @moduledoc """
  Builds preservation reports and protection decisions for timeline activities.
  """

  alias Orbital.Artifact.Encoding

  @preservation_report_schema_contract Orbital.Activity.Timeline.Model.preservation_report_schema_contract()
  @preservation_status_schema_contract Orbital.Activity.Timeline.Model.preservation_status_schema_contract()

  @doc """
  Builds an artifact-only lifecycle preservation summary for timeline activities.

  The report reuses `protection_decision/2` for each activity and returns only
  rows that are preservation-sensitive or require review. It does not mutate
  schedules, approve work, or execute commands.
  """
  def preservation_report(activities, opts \\ [])

  @doc false
  def preservation_report(
        %{"schema_contract" => @preservation_report_schema_contract} = preservation_report,
        _opts
      ) do
    preservation_report
  end

  @doc false
  def preservation_report(
        %{schema_contract: @preservation_report_schema_contract} = preservation_report,
        opts
      ) do
    preservation_report
    |> Encoding.stringify_keys()
    |> preservation_report(opts)
  end

  @doc false
  def preservation_report(activities, opts) when is_list(activities) do
    source = opts |> Keyword.get(:source, "timeline.activities") |> to_string()

    rows =
      activities
      |> Enum.with_index(1)
      |> Enum.map(fn {activity, sequence} ->
        protection_decision(activity, Keyword.put(opts, :sequence, sequence))
      end)

    preservation_rows =
      Enum.reject(rows, &(&1["protection_decision"] == "mutable"))

    review_count = Enum.count(rows, &(&1["protection_decision"] == "review_change"))
    preserve_count = Enum.count(rows, &(&1["protection_decision"] == "preserve"))

    %{
      "schema_contract" => @preservation_report_schema_contract,
      "model" => "artifact_only_lifecycle_preservation_summary",
      "source" => source,
      "activity_count" => length(rows),
      "mutable_activity_count" => Enum.count(rows, &(&1["protection_decision"] == "mutable")),
      "preserve_activity_count" => preserve_count,
      "review_change_activity_count" => review_count,
      "preservation_sensitive_activity_count" => preserve_count + review_count,
      "timeline_preservation_status" =>
        preservation_status_from_counts(
          preserve_count,
          review_count
        ),
      "protection_decision_counts" =>
        Orbital.Activity.Timeline.Rows.count_by(rows, "protection_decision"),
      "protection_category_counts" =>
        Orbital.Activity.Timeline.Rows.count_by(rows, "protection_category"),
      "protection_reason_counts" => Orbital.Activity.Timeline.Rows.count_by(rows, "reason"),
      "preserve_activity_ids" =>
        protection_decision_ids(
          rows,
          "preserve",
          "activity_id"
        ),
      "preserve_timeline_ids" =>
        protection_decision_ids(
          rows,
          "preserve",
          "timeline_id"
        ),
      "review_change_activity_ids" =>
        protection_decision_ids(
          rows,
          "review_change",
          "activity_id"
        ),
      "review_change_timeline_ids" =>
        protection_decision_ids(
          rows,
          "review_change",
          "timeline_id"
        ),
      "mutable_activity_ids" =>
        protection_decision_ids(
          rows,
          "mutable",
          "activity_id"
        ),
      "preservation_sensitive_activity_ids" =>
        preservation_rows
        |> Enum.map(& &1["activity_id"])
        |> Orbital.Activity.Timeline.Rows.sorted_uniq(),
      "preservation_sensitive_timeline_ids" =>
        preservation_rows
        |> Enum.map(& &1["timeline_id"])
        |> Orbital.Activity.Timeline.Rows.sorted_uniq(),
      "activity_id_sets_by_protection_decision" =>
        protection_id_sets_by_field(
          rows,
          "protection_decision",
          "activity_id"
        ),
      "timeline_id_sets_by_protection_decision" =>
        protection_id_sets_by_field(
          rows,
          "protection_decision",
          "timeline_id"
        ),
      "activity_id_sets_by_protection_category" => protection_category_activity_ids(rows),
      "timeline_id_sets_by_protection_category" =>
        protection_id_sets_by_field(
          rows,
          "protection_category",
          "timeline_id"
        ),
      "activity_id_sets_by_protection_reason" =>
        protection_id_sets_by_field(
          rows,
          "reason",
          "activity_id"
        ),
      "timeline_id_sets_by_protection_reason" =>
        protection_id_sets_by_field(
          rows,
          "reason",
          "timeline_id"
        ),
      "model_limits" => Orbital.Activity.Timeline.Model.model_limits(),
      "rows" => preservation_rows,
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_schedule_mutation",
        "scope" => "lifecycle_lock_approval_and_executed_preservation_review",
        "source" => source
      }
    }
  end

  @doc false
  def preservation_report(_activities, _opts),
    do: raise(ArgumentError, "activities must be a list")

  @doc """
  Builds an artifact-only preservation status preflight for one activity.

  The helper reuses `protection_decision/2`, so invalid activity inputs, locked
  or approved activities, and executed statuses are classified consistently with
  `preservation_report/2`. It does not mutate schedules, approve work, or
  execute commands.
  """
  def preservation_status(activity, opts \\ [])

  @doc false
  def preservation_status(
        %{"schema_contract" => @preservation_status_schema_contract} = preservation_status,
        _opts
      ) do
    preservation_status
  end

  @doc false
  def preservation_status(
        %{schema_contract: @preservation_status_schema_contract} = preservation_status,
        opts
      ) do
    preservation_status
    |> Encoding.stringify_keys()
    |> preservation_status(opts)
  end

  @doc false
  def preservation_status(activity, opts) do
    decision = protection_decision(activity, opts)

    status =
      case Map.get(decision, "protection_decision") do
        "review_change" -> "review_required"
        "preserve" -> "preservation_required"
        _decision -> "clear"
      end

    %{
      "schema_contract" => @preservation_status_schema_contract,
      "model" => "artifact_only_lifecycle_preservation_status",
      "timeline_preservation_status" => status,
      "requires_preservation" => status == "preservation_required",
      "requires_operator_review" => status == "review_required",
      "activity_id" => decision["activity_id"],
      "timeline_id" => decision["timeline_id"],
      "status" => decision["status"],
      "approval_status" => decision["approval_status"],
      "locked" => decision["locked"],
      "approved" => decision["approved"],
      "protection_decision" => decision["protection_decision"],
      "protection_category" => decision["protection_category"],
      "protection_reason" => decision["reason"],
      "timeline_identity" => decision["timeline_identity"],
      "invalid_activity_input" => decision["invalid_activity_input"],
      "invalid_activity_input_reason" => decision["invalid_activity_input_reason"],
      "model_limits" => Orbital.Activity.Timeline.Model.model_limits(),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_schedule_mutation",
        "scope" => "single_activity_lifecycle_preservation_preflight"
      }
    }
    |> Encoding.compact_map()
  end

  @doc """
  Classifies whether an activity should be preserved, reviewed, or left mutable.

  This is a deterministic policy-shape helper only. It does not mutate a
  schedule, approve work, or execute commands.
  """
  def protection_decision(activity, opts \\ []) do
    sequence = Keyword.get(opts, :sequence, 1)

    cond do
      Orbital.Activity.Timeline.Lifecycle.InvalidStateInputPolicy.invalid_row?(activity) ->
        activity
        |> Orbital.Activity.Timeline.Normalize.activity_to_map()
        |> Orbital.Activity.Timeline.Rows.invalid_activity_protection_decision()

      true ->
        case Orbital.Activity.Timeline.Normalize.activity_input_to_map(activity, sequence) do
          {:ok, activity} ->
            Orbital.Activity.Timeline.Normalize.valid_protection_decision(activity, opts)

          {:error, row} ->
            Orbital.Activity.Timeline.Rows.invalid_activity_protection_decision(row)
        end
    end
  end

  defp protection_decision_ids(rows, decision, field) do
    rows
    |> Enum.filter(&(&1["protection_decision"] == decision))
    |> Enum.map(& &1[field])
    |> Orbital.Activity.Timeline.Rows.sorted_uniq()
  end

  defp protection_category_activity_ids(rows) do
    protection_id_sets_by_field(
      rows,
      "protection_category",
      "activity_id"
    )
  end

  defp protection_id_sets_by_field(rows, group_field, id_field) do
    rows
    |> Enum.reject(&(is_nil(&1[group_field]) or is_nil(&1[id_field])))
    |> Enum.group_by(& &1[group_field], & &1[id_field])
    |> Enum.sort_by(fn {group, _ids} -> group end)
    |> Map.new(fn {group, ids} -> {group, Orbital.Activity.Timeline.Rows.sorted_uniq(ids)} end)
  end

  defp preservation_status_from_counts(_preserve_count, review_count) when review_count > 0,
    do: "review_required"

  defp preservation_status_from_counts(preserve_count, _review_count) when preserve_count > 0,
    do: "preservation_required"

  defp preservation_status_from_counts(_preserve_count, _review_count), do: "clear"
end
