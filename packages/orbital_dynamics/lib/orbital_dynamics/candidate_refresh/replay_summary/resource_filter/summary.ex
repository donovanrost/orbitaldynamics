defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ResourceFilter.Summary do
  @moduledoc false

  @blocking_fields ~w(
    resource_filter_spacecraft_counts resource_filter_resource_counts
    resource_filter_blocking_dimension_counts candidate_ids_by_spacecraft
    candidate_ids_by_resource candidate_ids_by_blocking_dimension
  )

  @direction_fields ~w(direction_counts directions candidate_ids_by_direction direction_routing)

  # Count, id and routing maps (and the directions list) copied as-is, in the order
  # the overall pressure tests them.
  @copied_fields ~w(suppressed_reason_counts) ++
                   @blocking_fields ++
                   @direction_fields ++ ~w(candidate_ids_by_suppressed_reason)

  @suppression_fields ~w(
    suppressed_reason_counts candidate_ids_by_spacecraft candidate_ids_by_resource
    candidate_ids_by_blocking_dimension candidate_ids_by_suppressed_reason
  ) ++ @direction_fields

  def summary(filter_summary, summary_source, replay_scope) do
    suppressed_candidate_count = summary_integer(filter_summary, "suppressed_candidate_count")

    invalid_resource_summary_input_count =
      summary_integer(filter_summary, "invalid_resource_summary_input_count")

    invalid_resource_summary_input_ids =
      Map.get(filter_summary, "invalid_resource_summary_input_ids")

    fields =
      Map.new(@copied_fields, fn
        "directions" -> {"directions", Map.get(filter_summary, "directions", [])}
        field -> {field, Map.get(filter_summary, field, %{})}
      end)

    present? = fn
      "directions" -> length(List.wrap(Map.fetch!(fields, "directions"))) > 0
      field -> map_size(Map.fetch!(fields, field)) > 0
    end

    invalid_ids? = invalid_resource_summary_input_ids not in [nil, []]

    %{
      "model" => "artifact_only_candidate_refresh_resource_filter_replay_summary",
      "source" => summary_source,
      "contract" => source_report_summary_contract(filter_summary, "resource_filter_report.v1"),
      "source_report_count" => summary_integer(filter_summary, "count"),
      "source_report_row_count" => summary_integer(filter_summary, "row_count"),
      "source_report_paths" => Map.get(filter_summary, "paths") || [],
      "suppressed_candidate_count" => suppressed_candidate_count,
      "invalid_resource_summary_input_count" => invalid_resource_summary_input_count,
      "invalid_resource_summary_input_ids" => invalid_resource_summary_input_ids,
      "trust_boundary_status" => Map.get(filter_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(filter_summary, "trust_boundaries", []),
      "branch_local_resource_filter_pressure" =>
        suppressed_candidate_count + invalid_resource_summary_input_count > 0 or
          Enum.any?(@copied_fields, present?) or invalid_ids?,
      "branch_local_candidate_suppression_pressure" =>
        suppressed_candidate_count > 0 or Enum.any?(@suppression_fields, present?),
      "branch_local_invalid_resource_summary_pressure" =>
        invalid_resource_summary_input_count > 0 or invalid_ids?,
      "branch_local_resource_blocking_pressure" => Enum.any?(@blocking_fields, present?),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_resource_filter_replay_summary",
        "resource_filter" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_resource_filter_replay_summary",
        "cadence_write" => "not_performed_by_summary",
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

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
