defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivityState.Summary do
  @moduledoc false

  # Count maps reported as `nil` when empty.
  @source_count_map_fields ~w(source_summary_model_counts source_summary_schema_contract_counts)

  # Count maps defaulting to `%{}`.
  @count_map_fields ~w(
    state_status_counts transition_decision_counts required_operator_action_counts
    import_action_counts activity_id_counts timeline_id_counts review_activity_id_counts
  )

  def summary(state_summary, summary_source, replay_scope) do
    row_count = summary_integer(state_summary, "row_count")
    review_required_count = summary_integer(state_summary, "review_required_count")

    fields =
      Map.new(
        @source_count_map_fields,
        &{&1, state_summary |> Map.get(&1, %{}) |> non_empty_map()}
      )
      |> Map.merge(Map.new(@count_map_fields, &{&1, Map.get(state_summary, &1, %{})}))
      |> Map.put(
        "action_routing",
        state_summary |> Map.get("action_routing", %{}) |> empty_map_if_nil()
      )

    present? = &(map_size(Map.fetch!(fields, &1)) > 0)

    review_action_counts =
      fields
      |> Map.fetch!("required_operator_action_counts")
      |> Enum.filter(fn {action, _count} ->
        is_binary(action) and String.starts_with?(action, "review")
      end)
      |> Map.new()

    review_pressure =
      review_required_count > 0 or map_size(review_action_counts) > 0 or
        present?.("review_activity_id_counts")

    routing_pressure =
      Enum.any?(
        ~w(activity_id_counts timeline_id_counts review_activity_id_counts action_routing),
        present?
      )

    %{
      "model" => "artifact_only_candidate_refresh_timeline_activity_state_replay_summary",
      "source" => summary_source,
      "contract" => source_report_summary_contract(state_summary, nil),
      "source_report_count" => summary_integer(state_summary, "count"),
      "source_report_row_count" => row_count,
      "source_report_paths" => Map.get(state_summary, "paths", []),
      "review_required_count" => review_required_count,
      "trust_boundary_status" => Map.get(state_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(state_summary, "trust_boundaries", []),
      "branch_local_timeline_activity_state_pressure" =>
        row_count > 0 or
          Enum.any?(
            ~w(state_status_counts transition_decision_counts import_action_counts),
            present?
          ) or review_pressure or routing_pressure,
      "branch_local_activity_state_review_pressure" => review_pressure,
      "branch_local_activity_state_action_pressure" => present?.("action_routing"),
      "branch_local_activity_state_routing_pressure" => routing_pressure,
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_timeline_activity_state_replay_summary",
        "timeline_mutation" => "not_performed_by_summary",
        "activity_state_application" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_timeline_activity_state_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "command_execution" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> compact_map()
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

  defp empty_map_if_nil(%{} = map), do: map
  defp empty_map_if_nil(_map), do: %{}

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
