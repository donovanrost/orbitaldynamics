defmodule OrbitalDynamics.Timeline.Rows do
  @moduledoc """
  Row-level classification and transition helpers shared by the timeline modules.
  """

  alias Orbital.Artifact.Encoding

  @executed_statuses OrbitalDynamics.Timeline.Model.executed_statuses()
  @protected_approval_statuses OrbitalDynamics.Activity.Lifecycle.protected_approval_statuses(
                                 :string
                               )
  @diff_activity_context_compare_fields OrbitalDynamics.Timeline.Model.diff_activity_context_compare_fields()
  @diff_compare_fields OrbitalDynamics.Timeline.Model.diff_compare_fields()

  @doc false
  def sorted_uniq(values) do
    values
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  @doc false
  def activity_input_to_timeline_row({activity, sequence}) do
    case OrbitalDynamics.Activity.Normalize.activity_input_to_map(activity, sequence) do
      {:ok, activity} ->
        OrbitalDynamics.Activity.Normalize.operational_timeline_row(activity, sequence)

      {:error, row} ->
        row
    end
  end

  @doc false
  def invalid_activity_protection_decision(row) do
    %{
      "activity_id" => row["activity_id"],
      "timeline_id" => row["timeline_id"],
      "status" => row["status"],
      "approval_status" => row["approval_status"],
      "locked" => row["locked"],
      "approved" => false,
      "timeline_identity" => row["timeline_identity"],
      "invalid_activity_input" => true,
      "invalid_activity_input_reason" => row["invalid_activity_input_reason"],
      "protection_decision" => "review_change",
      "protection_category" => "invalid_activity_input",
      "reason" => row["invalid_activity_input_reason"]
    }
    |> Encoding.compact_map()
  end

  @doc false
  def rows_by_timeline_id(rows) do
    OrbitalDynamics.Timeline.IdentityGroupingPolicy.rows_by_timeline_id(rows)
  end

  @doc false
  def duplicate_group_count(groups) do
    OrbitalDynamics.Timeline.CountSummaryPolicy.duplicate_group_count(groups)
  end

  @doc false
  def count_by(rows, field) do
    OrbitalDynamics.Timeline.CountSummaryPolicy.count_by(rows, field)
  end

  @doc false
  def optional_activity_to_map(activity) do
    OrbitalDynamics.Activity.Normalize.OptionalInputPolicy.convert(activity)
  end

  @doc false
  def preservation_sensitive_source?(%{"status" => status}) when status in @executed_statuses,
    do: true

  @doc false
  def preservation_sensitive_source?(source) do
    OrbitalDynamics.Timeline.ApprovalProtectionPolicy.preservation_sensitive_source?(
      source,
      @protected_approval_statuses
    )
  end

  @doc false
  def approval_protected?(source) do
    OrbitalDynamics.Timeline.ApprovalProtectionPolicy.approval_protected?(
      source,
      @protected_approval_statuses
    )
  end

  @doc false
  def changed_fields(source, replacement) do
    OrbitalDynamics.Timeline.DiffFieldSelectionPolicy.changed_fields(
      source,
      replacement,
      @diff_compare_fields,
      @diff_activity_context_compare_fields
    )
  end

  @doc false
  def review_significant_change?(changed_fields) do
    OrbitalDynamics.Timeline.DiffFieldSelectionPolicy.review_significant_change?(
      changed_fields,
      @diff_compare_fields
    )
  end

  @doc false
  def timeline_integrity_review?(row) do
    OrbitalDynamics.Timeline.RowStateClassificationPolicy.integrity_review?(row)
  end

  @doc false
  def timeline_integrity_issue_count(rows) do
    OrbitalDynamics.Timeline.IntegrityCountPolicy.timeline_integrity_issue_count(rows)
  end

  @doc false
  def invalid_activity_state_row?(activity) do
    OrbitalDynamics.Activity.Lifecycle.InvalidStateInputPolicy.invalid_row?(activity)
  end
end
