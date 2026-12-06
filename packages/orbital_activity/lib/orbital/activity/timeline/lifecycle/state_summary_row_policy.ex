defmodule Orbital.Activity.Timeline.Lifecycle.StateSummaryRowPolicy do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  def build(
        timeline_id,
        rank,
        planned_matches,
        realized_matches
      ) do
    cond do
      length(planned_matches) > 1 or length(realized_matches) > 1 ->
        duplicate_row(
          timeline_id,
          rank,
          planned_matches,
          realized_matches
        )

      Enum.any?(planned_matches ++ realized_matches, &(&1["invalid_activity_input"] == true)) ->
        invalid_row(
          timeline_id,
          rank,
          planned_matches,
          realized_matches
        )

      true ->
        planned_activity = List.first(planned_matches)
        realized_activity = List.first(realized_matches)

        planned_activity
        |> Orbital.Activity.Timeline.ActivityState.activity_lifecycle_state(realized_activity)
        |> Map.put("rank", rank)
    end
  end

  defp duplicate_row(timeline_id, rank, planned_matches, realized_matches) do
    %{
      "rank" => rank,
      "timeline_id" => timeline_id,
      "planned_activity_ids" => activity_ids(planned_matches),
      "realized_activity_ids" => activity_ids(realized_matches),
      "planned_duplicate_activity_count" =>
        Orbital.Activity.Timeline.Lifecycle.StateSummaryMetricsPolicy.duplicate_match_count(
          planned_matches
        ),
      "realized_duplicate_activity_count" =>
        Orbital.Activity.Timeline.Lifecycle.StateSummaryMetricsPolicy.duplicate_match_count(
          realized_matches
        ),
      "timeline_identity_collision" => true,
      "transition_decision" => "review",
      "review_required" => true,
      "required_operator_action" => "review_duplicate_timeline_identity",
      "required_operator_actions" => ["review_duplicate_timeline_identity"],
      "operator_action_reasons" => ["duplicate_timeline_identity"],
      "import_action" => "review_timeline_diff",
      "assumptions" => %{
        "artifact_only" => true,
        "no_schedule_mutation" => true,
        "no_operator_authority_grant" => true,
        "no_scheduler_handoff" => true,
        "no_command_execution" => true
      }
    }
    |> Encoding.compact_map()
  end

  defp invalid_row(timeline_id, rank, planned_matches, realized_matches) do
    invalid_rows =
      Enum.filter(planned_matches ++ realized_matches, &(&1["invalid_activity_input"] == true))

    %{
      "rank" => rank,
      "timeline_id" => timeline_id,
      "planned_activity_ids" => activity_ids(planned_matches),
      "realized_activity_ids" => activity_ids(realized_matches),
      "invalid_activity_input" => true,
      "invalid_activity_input_count" => length(invalid_rows),
      "invalid_activity_input_reasons" =>
        invalid_rows
        |> Enum.map(& &1["invalid_activity_input_reason"])
        |> Orbital.Activity.Timeline.Rows.sorted_uniq(),
      "transition_decision" => "review",
      "review_required" => true,
      "required_operator_action" => "review_invalid_activity_input",
      "required_operator_actions" => ["review_invalid_activity_input"],
      "operator_action_reasons" =>
        invalid_rows
        |> Enum.map(& &1["invalid_activity_input_reason"])
        |> Orbital.Activity.Timeline.Rows.sorted_uniq(),
      "import_action" => "review_timeline_diff",
      "assumptions" => %{
        "artifact_only" => true,
        "no_schedule_mutation" => true,
        "no_operator_authority_grant" => true,
        "no_scheduler_handoff" => true,
        "no_command_execution" => true
      }
    }
    |> Encoding.compact_map()
  end

  defp activity_ids(matches) do
    Orbital.Activity.Timeline.Lifecycle.StateSummaryMetricsPolicy.lifecycle_state_match_activity_ids(
      matches
    )
  end
end
