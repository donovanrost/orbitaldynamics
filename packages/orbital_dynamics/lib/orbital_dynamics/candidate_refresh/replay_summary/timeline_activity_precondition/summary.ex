defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivityPrecondition.Summary do
  @moduledoc false

  @count_fields ~w(blocked_precondition_count review_precondition_count invalid_activity_input_count)

  # Copied as-is, but `nil` when empty.
  @non_empty_map_fields ~w(source_summary_model_counts source_summary_schema_contract_counts)

  @dependency_fields ~w(
    dependency_activity_id_counts dependency_timeline_id_counts
    duplicate_dependency_activity_id_counts duplicate_dependency_timeline_id_counts
  )

  @exclusivity_fields ~w(
    exclusive_with_activity_id_counts exclusive_with_timeline_id_counts
    duplicate_exclusivity_activity_id_counts duplicate_exclusivity_timeline_id_counts
    allow_overlap_counts
  )

  @routing_fields ~w(activity_id_counts timeline_id_counts)

  @map_fields @dependency_fields ++
                @exclusivity_fields ++
                @routing_fields ++
                ~w(precondition_status_counts blocked_precondition_type_counts
                   review_precondition_type_counts invalid_activity_input_reason_counts)

  def summary(precondition_summary, summary_source, replay_scope) do
    row_count = summary_integer(precondition_summary, "row_count")

    fields =
      Map.new(@count_fields, &{&1, summary_integer(precondition_summary, &1)})
      |> Map.merge(
        Map.new(
          @non_empty_map_fields,
          &{&1, non_empty_map(Map.get(precondition_summary, &1, %{}))}
        )
      )
      |> Map.merge(Map.new(@map_fields, &{&1, Map.get(precondition_summary, &1, %{})}))
      |> Map.put(
        "invalid_activity_input_reasons",
        Map.get(precondition_summary, "invalid_activity_input_reasons", [])
      )

    %{
      "model" => "artifact_only_candidate_refresh_timeline_activity_precondition_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(
          precondition_summary,
          "timeline_activity_precondition_summary.v1"
        ),
      "source_report_count" => summary_integer(precondition_summary, "count"),
      "source_report_row_count" => row_count,
      "source_report_paths" => Map.get(precondition_summary, "paths", []),
      "trust_boundary_status" => Map.get(precondition_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(precondition_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_timeline_activity_precondition_replay_summary",
        "timeline_mutation" => "not_performed_by_summary",
        "activity_precondition_evaluation" => "not_performed_by_summary",
        "resource_authority" => "not_reserved_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_timeline_activity_precondition_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "command_execution" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> Map.merge(pressure(fields, row_count))
    |> compact_map()
  end

  defp pressure(fields, row_count) do
    field = &Map.fetch!(fields, &1)
    present? = &(map_size(field.(&1)) > 0)

    dependency = Enum.any?(@dependency_fields, present?)
    exclusivity = Enum.any?(@exclusivity_fields, present?)

    review =
      field.("review_precondition_count") > 0 or
        summary_integer(field.("precondition_status_counts"), "review_required") > 0 or
        present?.("review_precondition_type_counts")

    invalid_input =
      field.("invalid_activity_input_count") > 0 or
        present?.("invalid_activity_input_reason_counts")

    routing = Enum.any?(@routing_fields, present?)

    %{
      "branch_local_timeline_activity_precondition_pressure" =>
        row_count > 0 or field.("blocked_precondition_count") > 0 or
          field.("review_precondition_count") > 0 or
          present?.("precondition_status_counts") or
          present?.("blocked_precondition_type_counts") or
          review or dependency or exclusivity or invalid_input or routing,
      "branch_local_activity_precondition_review_pressure" => review,
      "branch_local_activity_precondition_dependency_pressure" => dependency,
      "branch_local_activity_precondition_exclusivity_pressure" => exclusivity,
      "branch_local_activity_precondition_invalid_input_pressure" => invalid_input,
      "branch_local_activity_precondition_routing_pressure" => routing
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

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
