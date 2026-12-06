defmodule Orbital.Review.OperatorReview.TimelinePrecondition do
  @moduledoc false

  alias Orbital.Review.Families.Support.CandidateRefreshWalk

  import Orbital.Review.Families.Support.RowSupport,
    only: [build_package: 4, compact_map: 1, review_id: 1, stringify_keys: 1]

  def package(summary) do
    {rows, source_artifact_id, provenance} = package_input(summary)

    build_package(
      rows,
      "timeline_activity_precondition_summary.v1",
      source_artifact_id,
      provenance
    )
  end

  def package_input(summary) do
    summary = stringify_keys(summary || %{})
    summary = Map.put_new(summary, "schema_contract", "timeline_activity_precondition_summary.v1")

    {
      rows(summary),
      Map.get(summary, "id") || Map.get(summary, "source") || Map.get(summary, "timeline_id") ||
        Map.get(summary, "activity_id") || "timeline_activity_precondition_summary",
      Map.get(summary, "provenance", %{})
    }
  end

  @walk %{
    stringify: false,
    direct: [
      ["accepted_planning_state", "source_timeline_activity_precondition_summary"],
      ["accepted_planning_state", "timeline_activity_precondition_summary"],
      ["mission_state", "source_timeline_activity_precondition_summary"],
      ["mission_state", "timeline_activity_precondition_summary"],
      ["source_timeline_activity_precondition_summary"],
      ["timeline_activity_precondition_summary"]
    ],
    result_contract: "timeline_activity_precondition_summary.v1",
    result_keys: [
      ["source_timeline_activity_precondition_summary"],
      ["timeline_activity_precondition_summary"]
    ]
  }

  def candidate_refresh_rows(artifact),
    do: CandidateRefreshWalk.rows(artifact, @walk, &source_summary_rows/2)

  def source_summary_rows(summaries, source) when is_list(summaries) do
    summaries
    |> Enum.with_index()
    |> Enum.flat_map(fn {summary, index} ->
      source_summary_rows(summary, "#{source}[#{index}]")
    end)
  end

  def source_summary_rows(%{} = summary, source) do
    summary
    |> stringify_keys()
    |> rows("#{source}.summary")
  end

  def source_summary_rows(_summary, _source), do: []

  def rows(%{} = summary, source \\ "timeline_activity_precondition_summary.summary") do
    summary = stringify_keys(summary)
    [review_row(summary, 1, source)]
  end

  defp review_row(summary, index, source) do
    subject_id = summary["timeline_id"] || summary["activity_id"]
    required_operator_action = required_operator_action(summary)
    reason = reason(summary)

    %{
      "id" => review_id(["timeline_activity_precondition", subject_id, index]),
      "review_type" => "timeline_activity_precondition_review",
      "source" => source,
      "subject_id" => subject_id,
      "timeline_id" => summary["timeline_id"],
      "activity_id" => summary["activity_id"],
      "activity_type" => summary["activity_type"],
      "precondition_status" => summary["precondition_status"],
      "blocked_precondition_count" => summary["blocked_precondition_count"],
      "review_precondition_count" => summary["review_precondition_count"],
      "blocked_precondition_types" => summary["blocked_precondition_types"],
      "review_precondition_types" => summary["review_precondition_types"],
      "preconditions" => summary["preconditions"],
      "dependency_activity_ids" => summary["dependency_activity_ids"],
      "dependency_timeline_ids" => summary["dependency_timeline_ids"],
      "exclusive_with_activity_ids" => summary["exclusive_with_activity_ids"],
      "exclusive_with_timeline_ids" => summary["exclusive_with_timeline_ids"],
      "duplicate_dependency_activity_ids" => summary["duplicate_dependency_activity_ids"],
      "duplicate_dependency_timeline_ids" => summary["duplicate_dependency_timeline_ids"],
      "duplicate_exclusivity_activity_ids" => summary["duplicate_exclusivity_activity_ids"],
      "duplicate_exclusivity_timeline_ids" => summary["duplicate_exclusivity_timeline_ids"],
      "allow_overlap" => summary["allow_overlap"],
      "invalid_activity_input" => summary["invalid_activity_input"],
      "invalid_activity_input_reason" => summary["invalid_activity_input_reason"],
      "timeline_identity" => summary["timeline_identity"],
      "action" => required_operator_action,
      "required_operator_action" => required_operator_action,
      "approval_status" => approval_status(summary),
      "reason" => reason,
      "operator_action_reason" => reason,
      "source_timeline_activity_precondition_summary" => summary
    }
    |> compact_map()
  end

  defp required_operator_action(%{"invalid_activity_input" => true}),
    do: "review_invalid_activity_input"

  defp required_operator_action(%{"precondition_status" => "blocked"}),
    do: "review_blocked_activity_precondition"

  defp required_operator_action(%{"precondition_status" => "review_required"}),
    do: "review_activity_precondition"

  defp required_operator_action(%{"precondition_status" => "clear"}),
    do: "record_activity_precondition"

  defp required_operator_action(_summary), do: "review_activity_precondition"

  defp approval_status(%{"precondition_status" => "clear"}), do: "not_required"
  defp approval_status(_summary), do: "operator_review_required"

  defp reason(%{"invalid_activity_input" => true} = summary) do
    summary["invalid_activity_input_reason"] || "invalid_activity_input"
  end

  defp reason(%{"precondition_status" => "blocked"}), do: "blocked_activity_precondition"

  defp reason(%{"precondition_status" => "review_required"}),
    do: "activity_precondition_review_required"

  defp reason(%{"precondition_status" => "clear"}), do: "activity_precondition_clear"
  defp reason(_summary), do: "activity_precondition_review_required"
end
