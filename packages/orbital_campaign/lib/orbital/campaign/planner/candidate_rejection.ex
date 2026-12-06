defmodule Orbital.Campaign.Planner.CandidateRejection do
  @moduledoc """
  Builds the `candidate_rejection_report.v2` artifact from campaign candidates.
  """

  alias Orbital.Artifact.Encoding

  @candidate_rejection_schema_contract Orbital.Activity.Timeline.Model.candidate_rejection_schema_contract()
  @candidate_rejection_reasons Orbital.Activity.Timeline.Model.candidate_rejection_reasons()

  @doc """
  Builds a `candidate_rejection_report.v2` from candidate activities.

  The report is an explanation artifact. It preserves declared and safely
  derived rejection reasons without selecting replacements, mutating schedules,
  or executing operational work.
  """
  def candidate_rejection_report(candidates, opts \\ [])

  @doc false
  def candidate_rejection_report(
        %{"schema_contract" => @candidate_rejection_schema_contract} = report,
        _opts
      ) do
    report
  end

  @doc false
  def candidate_rejection_report(
        %{schema_contract: @candidate_rejection_schema_contract} = report,
        opts
      ) do
    report
    |> Encoding.stringify_keys()
    |> candidate_rejection_report(opts)
  end

  @doc false
  def candidate_rejection_report(candidates, opts) when is_list(candidates) do
    source = opts |> Keyword.get(:source, "candidate_activities") |> to_string()

    rows =
      candidates
      |> Enum.with_index(1)
      |> Enum.map(&candidate_rejection_row/1)

    %{
      "schema_contract" => @candidate_rejection_schema_contract,
      "model" => "artifact_only_candidate_rejection_explanation",
      "source" => source,
      "candidate_count" => length(rows),
      "row_count" => length(rows),
      "rejected_count" => Enum.count(rows, &(&1["rejection_status"] == "rejected")),
      "not_rejected_count" => Enum.count(rows, &(&1["rejection_status"] == "not_rejected")),
      "invalid_candidate_input_count" =>
        Enum.count(rows, &("invalid_candidate_input" in &1["rejection_reasons"])),
      "reviewable_count" => Enum.count(rows, & &1["reviewable"]),
      "rejection_reason_counts" => reason_counts(rows),
      "rejected_candidate_ids" =>
        candidate_rejection_row_ids(rows, &(&1["rejection_status"] == "rejected")),
      "not_rejected_candidate_ids" =>
        candidate_rejection_row_ids(rows, &(&1["rejection_status"] == "not_rejected")),
      "reviewable_candidate_ids" => candidate_rejection_row_ids(rows, & &1["reviewable"]),
      "invalid_candidate_input_ids" =>
        candidate_rejection_row_ids(
          rows,
          &("invalid_candidate_input" in &1["rejection_reasons"])
        ),
      "candidate_id_sets_by_rejection_reason" => candidate_id_sets_by_rejection_reason(rows),
      "candidate_ids_by_required_operator_action" =>
        candidate_ids_by_required_operator_action(rows),
      "required_operator_action_counts" =>
        Orbital.Activity.Timeline.Rows.count_by(rows, "required_operator_action"),
      "model_limits" => [
        "artifact_only",
        "does_not_select_candidates",
        "does_not_mutate_schedules",
        "derived_reasons_use_declared_candidate_fields"
      ],
      "rows" => rows,
      "assumptions" => %{
        "scope" =>
          "candidate rejection explanations preserve declared and locally-derived evidence only",
        "reviewability" =>
          "rows with any rejection reason are reviewable unless the candidate explicitly sets reviewable false",
        "unknown_declared_reasons" =>
          "unrecognized declared reasons are preserved as declared_rejection with raw reason evidence"
      }
    }
  end

  @doc false
  def candidate_rejection_report(_candidates, _opts),
    do: raise(ArgumentError, "candidate activities must be a list")

  defp candidate_rejection_row({candidate, sequence}) do
    {activity, timeline_row} =
      case Orbital.Activity.Timeline.Normalize.activity_input_to_map(candidate, sequence) do
        {:ok, activity} ->
          {activity,
           Orbital.Activity.Timeline.Normalize.operational_timeline_row(activity, sequence)}

        {:error, row} ->
          {%{}, row}
      end

    candidate_id = candidate_id(activity, timeline_row, sequence)
    reasons = candidate_rejection_reasons(activity, timeline_row)
    reviewable = candidate_reviewable?(activity, reasons)
    rejection_status = if reasons == [], do: "not_rejected", else: "rejected"
    action = if reviewable, do: "review_candidate_rejection", else: "none"

    %{
      "id" => "candidate_rejection:#{sequence}:#{candidate_id}",
      "candidate_id" => candidate_id,
      "activity_id" => timeline_row["activity_id"],
      "timeline_id" => timeline_row["timeline_id"],
      "activity_type" => timeline_row["activity_type"],
      "operational_kind" => timeline_row["operational_kind"],
      "source_window_id" => timeline_row["source_window_id"],
      "source_window_type" => timeline_row["source_window_type"],
      "rejection_status" => rejection_status,
      "primary_rejection_reason" => List.first(reasons),
      "rejection_reasons" => reasons,
      "reason_count" => length(reasons),
      "reviewable" => reviewable,
      "required_operator_action" => action,
      "violated_constraint" =>
        Orbital.Activity.Timeline.Normalize.first_scalar_string(activity, [
          "violated_constraint",
          "constraint"
        ]),
      "required_margin" =>
        Orbital.Activity.Timeline.Normalize.first_number(activity, [
          "required_margin",
          "required_margin_value"
        ]),
      "actual_margin" =>
        Orbital.Activity.Timeline.Normalize.first_number(activity, [
          "actual_margin",
          "observed_margin"
        ]),
      "declared_rejection_reasons" => declared_rejection_reason_values(activity),
      "activity_context" => timeline_row["activity_context"]
    }
    |> Encoding.compact_map()
  end

  defp candidate_id(activity, timeline_row, sequence) do
    [
      Orbital.Activity.Timeline.Normalize.first_scalar_string(activity, [
        "candidate_id",
        "id",
        "activity_id"
      ]),
      timeline_row["activity_id"],
      "candidate:#{sequence}"
    ]
    |> Enum.find(&(is_binary(&1) and Orbital.Activity.Timeline.Normalize.stable_activity_id?(&1)))
  end

  defp candidate_rejection_reasons(activity, timeline_row) do
    (declared_candidate_rejection_reasons(activity) ++
       derive(activity, timeline_row))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp declared_candidate_rejection_reasons(activity) do
    Orbital.Activity.Timeline.CandidateRejectionVocabulary.declared(
      activity,
      @candidate_rejection_reasons
    )
  end

  defp declared_rejection_reason_values(activity) do
    Orbital.Activity.Timeline.CandidateRejectionVocabulary.declared_values(activity)
  end

  defp candidate_reviewable?(_activity, []), do: false

  defp candidate_reviewable?(activity, _reasons) do
    case Orbital.Activity.Timeline.Normalize.first_boolean(activity, [
           "reviewable",
           "candidate_reviewable"
         ]) do
      false -> false
      _value -> true
    end
  end

  defp derive(activity, timeline_row) do
    []
    |> maybe_add_reason(timeline_row["invalid_activity_input"] == true, "invalid_candidate_input")
    |> maybe_add_reason(station_unavailable?(activity), "station_unavailable")
    |> maybe_add_reason(station_reserved?(activity), "station_reserved")
    |> maybe_add_reason(station_capacity_reduced?(activity), "station_capacity_reduced")
    |> maybe_add_reason(locked_overlap?(activity), "overlaps_locked_timeline_item")
    |> maybe_add_reason(
      first_boolean(activity, ["payload_available"]) == false,
      "payload_unavailable"
    )
    |> maybe_add_reason(
      first_boolean(activity, ["antenna_available"]) == false,
      "antenna_unavailable"
    )
    |> maybe_add_reason(negative_margin?(activity, ["fuel_margin"]), "fuel_margin_too_low")
    |> maybe_add_reason(negative_margin?(activity, ["storage_margin"]), "storage_full")
    |> maybe_add_reason(
      negative_margin?(activity, ["battery_margin", "power_margin", "battery_state_of_charge"]),
      "battery_margin_too_low"
    )
    |> maybe_add_reason(contact_too_short?(activity), "contact_too_short")
    |> maybe_add_reason(policy_blocked?(activity), "policy_blocked")
    |> maybe_add_reason(stale_state?(activity), "stale_state")
    |> maybe_add_reason(model_incompatible?(activity), "model_incompatible")
    |> maybe_add_reason(quality_gate_failed?(activity), "quality_gate_failed")
  end

  defp maybe_add_reason(reasons, true, reason), do: [reason | reasons]
  defp maybe_add_reason(reasons, _condition, _reason), do: reasons

  defp station_unavailable?(activity) do
    Orbital.Activity.Timeline.CandidateRejectionVocabulary.station_unavailable?(activity)
  end

  defp station_reserved?(activity) do
    Orbital.Activity.Timeline.CandidateRejectionVocabulary.station_reserved?(activity)
  end

  defp station_capacity_reduced?(activity) do
    Orbital.Activity.Timeline.CandidateRejectionVocabulary.station_capacity_reduced?(activity)
  end

  defp locked_overlap?(activity) do
    Orbital.Activity.Timeline.CandidateRejectionVocabulary.locked_overlap?(activity)
  end

  defp negative_margin?(activity, fields) do
    Orbital.Activity.Timeline.CandidateRejectionVocabulary.negative_margin?(activity, fields)
  end

  defp contact_too_short?(activity) do
    Orbital.Activity.Timeline.CandidateRejectionVocabulary.contact_too_short?(activity)
  end

  defp policy_blocked?(activity) do
    Orbital.Activity.Timeline.CandidateRejectionVocabulary.policy_blocked?(activity)
  end

  defp stale_state?(activity) do
    Orbital.Activity.Timeline.CandidateRejectionVocabulary.stale_state?(activity)
  end

  defp model_incompatible?(activity) do
    Orbital.Activity.Timeline.CandidateRejectionVocabulary.model_incompatible?(activity)
  end

  defp quality_gate_failed?(activity) do
    Orbital.Activity.Timeline.CandidateRejectionVocabulary.quality_gate_failed?(activity)
  end

  defp first_boolean(activity, fields) do
    Orbital.Activity.Timeline.Normalize.BooleanPolicy.first_boolean(activity, fields)
  end

  defp reason_counts(rows) do
    rows
    |> Enum.flat_map(& &1["rejection_reasons"])
    |> Enum.frequencies()
  end

  defp candidate_rejection_row_ids(rows, predicate) do
    rows
    |> Enum.filter(predicate)
    |> Enum.map(& &1["candidate_id"])
    |> sorted_uniq()
  end

  defp candidate_id_sets_by_rejection_reason(rows) do
    rows
    |> Enum.flat_map(fn row ->
      row
      |> Map.get("rejection_reasons", [])
      |> Enum.map(&{&1, row["candidate_id"]})
    end)
    |> Enum.group_by(fn {reason, _candidate_id} -> reason end, fn {_reason, candidate_id} ->
      candidate_id
    end)
    |> Map.new(fn {reason, candidate_ids} -> {reason, sorted_uniq(candidate_ids)} end)
  end

  defp candidate_ids_by_required_operator_action(rows) do
    rows
    |> Enum.group_by(& &1["required_operator_action"], & &1["candidate_id"])
    |> Map.new(fn {action, candidate_ids} -> {action, sorted_uniq(candidate_ids)} end)
  end

  defp sorted_uniq(values) do
    values
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end
end
