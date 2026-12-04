defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivityLifecycleState.Summary do
  @moduledoc false

  # Count maps reported as `nil` when empty.
  @source_count_map_fields ~w(source_summary_model_counts source_summary_schema_contract_counts)

  # Count maps showing lifecycle evidence, before and after the provenance count.
  @evidence_map_fields ~w(
    invalid_activity_input_reason_counts transition_decision_counts
    status_transition_decision_counts approval_transition_decision_counts
    planned_status_category_counts realized_status_category_counts
    planned_approval_category_counts realized_approval_category_counts
    status_transition_category_counts approval_transition_category_counts
  )
  @provenance_evidence_map_fields ~w(
    transition_application_provenance_helper_counts
    transition_application_provenance_category_counts
    transition_application_provenance_operator_action_reason_counts
    protection_decision_counts protection_category_counts
  )

  # Count maps defaulting to `%{}`.
  @count_map_fields @evidence_map_fields ++
                      @provenance_evidence_map_fields ++
                      ~w(required_operator_action_counts import_action_counts activity_id_counts
                         timeline_id_counts review_activity_id_counts)

  @doc "Every count map the lifecycle summary carries."
  def count_map_fields, do: @source_count_map_fields ++ @count_map_fields

  def summary(lifecycle_summary, summary_source, replay_scope) do
    counts =
      Map.new(
        ~w(row_count review_required_count invalid_activity_input_count
           transition_application_provenance_count),
        &{&1, summary_integer(lifecycle_summary, &1)}
      )

    fields =
      Map.new(
        @source_count_map_fields,
        &{&1, lifecycle_summary |> Map.get(&1, %{}) |> non_empty_map()}
      )
      |> Map.merge(Map.new(@count_map_fields, &{&1, Map.get(lifecycle_summary, &1, %{})}))
      |> Map.merge(%{
        "invalid_activity_input_reasons" =>
          Map.get(lifecycle_summary, "invalid_activity_input_reasons", []),
        "action_routing" =>
          lifecycle_summary |> Map.get("action_routing", %{}) |> empty_map_if_nil()
      })

    %{
      "model" =>
        "artifact_only_candidate_refresh_timeline_activity_lifecycle_state_replay_summary",
      "source" => summary_source,
      "contract" => source_report_summary_contract(lifecycle_summary, nil),
      "source_report_count" => summary_integer(lifecycle_summary, "count"),
      "source_report_row_count" => counts["row_count"],
      "source_report_paths" => Map.get(lifecycle_summary, "paths", []),
      "review_required_count" => counts["review_required_count"],
      "invalid_activity_input_count" => counts["invalid_activity_input_count"],
      "transition_application_provenance_count" =>
        counts["transition_application_provenance_count"],
      "trust_boundary_status" => Map.get(lifecycle_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(lifecycle_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_timeline_activity_lifecycle_state_replay_summary",
        "timeline_mutation" => "not_performed_by_summary",
        "activity_lifecycle_application" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_timeline_activity_lifecycle_state_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "command_execution" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(pressure(fields, counts))
    |> Map.merge(fields)
    |> compact_map()
  end

  defp pressure(fields, counts) do
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)

    review_action_counts =
      fields
      |> Map.fetch!("required_operator_action_counts")
      |> Enum.filter(fn {action, _count} ->
        is_binary(action) and String.starts_with?(action, "review")
      end)
      |> Map.new()

    evidence =
      counts["row_count"] > 0 or counts["invalid_activity_input_count"] > 0 or
        Enum.any?(@evidence_map_fields, present?) or
        counts["transition_application_provenance_count"] > 0 or
        Enum.any?(@provenance_evidence_map_fields, present?)

    review =
      counts["review_required_count"] > 0 or map_size(review_action_counts) > 0 or
        present?.("review_activity_id_counts")

    routing =
      Enum.any?(
        ~w(activity_id_counts timeline_id_counts review_activity_id_counts action_routing),
        present?
      )

    %{
      "branch_local_timeline_activity_lifecycle_state_pressure" => evidence or review or routing,
      "branch_local_activity_lifecycle_review_pressure" => review,
      "branch_local_activity_lifecycle_action_pressure" => present?.("action_routing"),
      "branch_local_activity_lifecycle_routing_pressure" => routing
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
