defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.CommandWindow.Summary do
  @moduledoc false

  @map_fields ~w(
    direction_counts activity_ids_by_direction window_ids_by_direction direction_routing
    required_operator_action_counts
  )

  def summary(command_summary, summary_source, replay_scope) do
    fields = fields(command_summary)

    %{
      "model" => "artifact_only_candidate_refresh_command_window_replay_summary",
      "source" => summary_source,
      "contract" => source_report_summary_contract(command_summary, "command_window_report.v1"),
      "source_report_count" => summary_integer(command_summary, "count"),
      "source_report_row_count" => summary_integer(command_summary, "row_count"),
      "source_report_paths" => Map.get(command_summary, "paths", []),
      "trust_boundary_status" => Map.get(command_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(command_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_command_window_replay_summary",
        "command_execution" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_command_window_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> Map.merge(pressure(fields))
    |> compact_map()
  end

  def pressure_fields(command_summary), do: command_summary |> fields() |> pressure()

  defp fields(command_summary) do
    Map.new(@map_fields, &{&1, Map.get(command_summary, &1, %{})})
    |> Map.merge(%{
      "command_feedback_count" => summary_integer(command_summary, "command_feedback_count"),
      "input_keys" => Map.get(command_summary, "input_keys", [])
    })
  end

  defp pressure(fields) do
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)

    feedback =
      Map.fetch!(fields, "command_feedback_count") > 0 or Map.fetch!(fields, "input_keys") != []

    action = present?.("required_operator_action_counts")

    %{
      "branch_local_command_window_pressure" => feedback or Enum.any?(@map_fields, present?),
      "branch_local_command_feedback_pressure" => feedback,
      "branch_local_command_window_action_pressure" => action
    }
  end

  defp source_report_summary_contract(summary, default_contract) when map_size(summary) > 0 do
    case Map.get(summary, "contract", default_contract) do
      contract when is_binary(contract) and contract != "" -> contract
      _contract -> nil
    end
  end

  defp source_report_summary_contract(_summary, _default_contract), do: nil

  defp summary_integer(%{} = summary, field) do
    case Map.get(summary, field) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {integer, ""} -> integer
          _parse -> 0
        end

      _value ->
        0
    end
  end

  defp summary_integer(_summary, _field), do: 0

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
