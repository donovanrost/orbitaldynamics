defmodule Orbital.CampaignEvidence.CandidateRefresh.OperationalFeedback.TimelineDiffCommandRows do
  @moduledoc false

  alias Orbital.CampaignEvidence.CandidateRefresh.OperationalFeedback.RowValues
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.Direction

  def timeline_diff_changed_command_feedback_row?(%{} = row) do
    timeline_diff_status(row) == "changed" and
      timeline_diff_command_activity?(row) and
      timeline_diff_changed_command_key(row) not in [nil, ""] and
      is_number(timeline_diff_changed_command_success_factor(row))
  end

  def merge_changed_command_feedback(row, feedback) do
    command_key = timeline_diff_changed_command_key(row)
    factor = timeline_diff_changed_command_success_factor(row)

    update_in(feedback, ["command_success_rate"], fn values ->
      values
      |> RowValues.ensure_map()
      |> Map.update(command_key, factor, &min(&1, factor))
    end)
  end

  defp timeline_diff_status(row), do: RowValues.normalized_token(row["diff_status"])

  defp timeline_diff_command_activity?(row) do
    timeline_diff_command_activity?(row, "source") or
      timeline_diff_command_activity?(row, "replacement")
  end

  defp timeline_diff_command_activity?(row, side) do
    activity_type =
      row["#{side}_activity_type"] ||
        get_in(row, ["#{side}_activity_context", "activity_type"]) ||
        get_in(row, ["#{side}_activity_context", "type"])

    direction = row["#{side}_direction"] || get_in(row, ["#{side}_activity_context", "direction"])

    activity_type = RowValues.normalized_token(activity_type)
    direction = Direction.normalize(direction)

    activity_type in ["command", "health_check"] or
      direction in ["command", "uplink", "health_check"]
  end

  defp timeline_diff_changed_command_key(row) do
    RowValues.stable_id_or_nil(
      row["replacement_command_window_id"] ||
        row["source_command_window_id"] ||
        get_in(row, ["replacement_activity_context", "command_window_id"]) ||
        get_in(row, ["source_activity_context", "command_window_id"]) ||
        row["replacement_activity_id"] ||
        row["source_activity_id"] ||
        get_in(row, ["replacement_activity_context", "id"]) ||
        get_in(row, ["source_activity_context", "id"]) ||
        row["timeline_id"]
    )
  end

  defp timeline_diff_changed_command_success_factor(row) do
    case RowValues.first_number(row, [
           "command_success_factor",
           "replacement_command_success_factor",
           ["replacement_activity_context", "command_success_factor"]
         ]) do
      factor when is_number(factor) ->
        RowValues.unit_interval(factor)

      _factor ->
        timeline_diff_changed_command_result_factor(row) ||
          timeline_diff_changed_source_command_success_factor(row)
    end
  end

  defp timeline_diff_changed_source_command_success_factor(row) do
    case RowValues.first_number(row, [
           "source_command_success_factor",
           ["source_activity_context", "command_success_factor"]
         ]) do
      factor when is_number(factor) and factor < 1.0 -> RowValues.unit_interval(factor)
      _factor -> nil
    end
  end

  defp timeline_diff_changed_command_result_factor(row) do
    cond do
      false in [
        row["command_success"],
        row["replacement_command_success"],
        get_in(row, ["replacement_activity_context", "command_success"]),
        get_in(row, ["source_activity_context", "command_success"])
      ] ->
        0.0

      RowValues.failure_token?(
        row["command_result"] ||
          row["replacement_command_result"] ||
          get_in(row, ["replacement_activity_context", "command_result"]) ||
            get_in(row, ["source_activity_context", "command_result"])
      ) ->
        0.0

      RowValues.failure_token?(
        row["replacement_status"] ||
          get_in(row, ["replacement_activity_context", "status"]) ||
            get_in(row, ["replacement_activity_context", "realized_status"])
      ) ->
        0.0

      true ->
        nil
    end
  end
end
