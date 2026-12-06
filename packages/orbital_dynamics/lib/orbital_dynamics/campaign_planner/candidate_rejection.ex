defmodule OrbitalDynamics.CampaignPlanner.CandidateRejection do
  @moduledoc """
  Builds the `candidate_rejection_report.v1` artifact from campaign candidates.
  """

  alias Orbital.Artifact.Encoding

  @candidate_rejection_schema_contract OrbitalDynamics.Timeline.Model.candidate_rejection_schema_contract()
  @candidate_rejection_reasons OrbitalDynamics.Timeline.Model.candidate_rejection_reasons()

  @doc """
  Builds a `candidate_rejection_report.v1` from candidate activities.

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
      "required_operator_action_counts" => OrbitalDynamics.Timeline.CountSummaryPolicy.count_by(rows, "required_operator_action"),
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
      case OrbitalDynamics.Activity.Normalize.activity_input_to_map(candidate, sequence) do
        {:ok, activity} ->
          {activity,
           OrbitalDynamics.Activity.Normalize.operational_timeline_row(activity, sequence)}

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
        OrbitalDynamics.Activity.Normalize.first_scalar_string(activity, [
          "violated_constraint",
          "constraint"
        ]),
      "required_margin" =>
        OrbitalDynamics.Activity.Normalize.first_number(activity, [
          "required_margin",
          "required_margin_value"
        ]),
      "actual_margin" =>
        OrbitalDynamics.Activity.Normalize.first_number(activity, [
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
      OrbitalDynamics.Activity.Normalize.first_scalar_string(activity, [
        "candidate_id",
        "id",
        "activity_id"
      ]),
      timeline_row["activity_id"],
      "candidate:#{sequence}"
    ]
    |> Enum.find(&(is_binary(&1) and OrbitalDynamics.Activity.Normalize.stable_activity_id?(&1)))
  end

  defp candidate_rejection_reasons(activity, timeline_row) do
    (declared_candidate_rejection_reasons(activity) ++
       derived_candidate_rejection_reasons(activity, timeline_row))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp declared_candidate_rejection_reasons(activity) do
    OrbitalDynamics.Timeline.CandidateRejectionReasonPolicy.declared(
      activity,
      @candidate_rejection_reasons
    )
  end

  defp declared_rejection_reason_values(activity) do
    OrbitalDynamics.Timeline.CandidateRejectionReasonPolicy.declared_values(activity)
  end

  defp derived_candidate_rejection_reasons(activity, timeline_row) do
    OrbitalDynamics.Timeline.CandidateRejectionDerivedReasonPolicy.derive(
      activity,
      timeline_row
    )
  end

  defp candidate_reviewable?(_activity, []), do: false

  defp candidate_reviewable?(activity, _reasons) do
    case OrbitalDynamics.Activity.Normalize.first_boolean(activity, [
           "reviewable",
           "candidate_reviewable"
         ]) do
      false -> false
      _value -> true
    end
  end

  defp reason_counts(rows) do
    OrbitalDynamics.Timeline.CandidateRejectionSummaryPolicy.reason_counts(rows)
  end

  defp candidate_rejection_row_ids(rows, predicate) do
    OrbitalDynamics.Timeline.CandidateRejectionSummaryPolicy.candidate_rejection_row_ids(
      rows,
      predicate
    )
  end

  defp candidate_id_sets_by_rejection_reason(rows) do
    OrbitalDynamics.Timeline.CandidateRejectionSummaryPolicy.candidate_id_sets_by_rejection_reason(
      rows
    )
  end

  defp candidate_ids_by_required_operator_action(rows) do
    OrbitalDynamics.Timeline.CandidateRejectionSummaryPolicy.candidate_ids_by_required_operator_action(
      rows
    )
  end

end
