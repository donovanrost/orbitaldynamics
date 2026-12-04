defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ResourceProjection.Summary do
  @moduledoc false

  @count_fields ~w(
    projected_resource_count invalid_activity_input_count invalid_resource_summary_input_count
  )

  # Omitted from the summary when empty.
  @non_empty_map_fields ~w(source_artifact_type_counts source_flow_summary_model_counts)

  @activity_map_fields ~w(
    resource_pressure_activity_id_counts resource_pressure_activity_ids_by_status
    resource_pressure_activity_ids_by_type resource_pressure_activity_ids_by_ground_station
    resource_pressure_activity_ids_by_spacecraft
  )

  @map_fields ~w(
    resource_pressure_status_counts ground_station_counts resource_projection_spacecraft_counts
    resource_pressure_type_counts resource_pressure_direction_counts
    resource_pressure_activity_ids_by_direction resource_pressure_direction_routing
  ) ++ @activity_map_fields

  # Copied as-is, nil when absent.
  @evidence_map_fields ~w(
    resource_pressure_ground_station_ids_by_type resource_pressure_source_window_ids_by_status
    resource_pressure_source_window_ids_by_type
    resource_pressure_station_calendar_entry_ids_by_status
    resource_pressure_station_calendar_entry_ids_by_type
    resource_pressure_station_calendar_provider_ids_by_status
    resource_pressure_station_calendar_provider_ids_by_type
    resource_pressure_station_calendar_provider_entry_ids_by_status
    resource_pressure_station_calendar_provider_entry_ids_by_type
  )

  @invalid_input_id_fields ~w(invalid_activity_input_ids invalid_resource_summary_input_ids)

  def summary(projection_summary, summary_source, replay_scope) do
    fields = fields(projection_summary)

    %{
      "model" => "artifact_only_candidate_refresh_resource_projection_replay_summary",
      "source" => summary_source,
      "contract" =>
        source_report_summary_contract(projection_summary, "resource_projection_report.v1"),
      "source_report_count" => summary_integer(projection_summary, "count"),
      "source_report_row_count" => summary_integer(projection_summary, "row_count"),
      "source_report_paths" => Map.get(projection_summary, "paths") || [],
      "trust_boundary_status" => Map.get(projection_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(projection_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_resource_projection_replay_summary",
        "resource_projection" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_resource_projection_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(
      Map.new(@non_empty_map_fields, fn field ->
        {field, projection_summary |> Map.get(field, %{}) |> non_empty_map()}
      end)
    )
    |> Map.merge(fields)
    |> Map.merge(pressure(fields))
    |> compact_map()
  end

  def pressure_fields(projection_summary), do: projection_summary |> fields() |> pressure()

  defp pressure(fields) do
    count = &Map.fetch!(fields, &1)
    present? = &(map_size(Map.fetch!(fields, &1)) > 0)

    routing =
      Enum.any?(
        ~w(resource_pressure_status_counts resource_pressure_type_counts ground_station_counts
           resource_projection_spacecraft_counts) ++
          @activity_map_fields ++ ~w(resource_pressure_direction_counts),
        present?
      ) or length(List.wrap(Map.fetch!(fields, "resource_pressure_directions"))) > 0 or
        present?.("resource_pressure_activity_ids_by_direction") or
        present?.("resource_pressure_direction_routing") or
        Enum.any?(@evidence_map_fields, &(map_size(Map.fetch!(fields, &1) || %{}) > 0))

    invalid_input =
      count.("invalid_activity_input_count") + count.("invalid_resource_summary_input_count") > 0 or
        Enum.any?(@invalid_input_id_fields, &(Map.fetch!(fields, &1) not in [nil, []]))

    projected = count.("projected_resource_count") > 0

    %{
      "branch_local_resource_projection_pressure" => projected or invalid_input or routing,
      "branch_local_projected_resource_pressure" => projected or routing,
      "branch_local_invalid_resource_projection_pressure" => invalid_input,
      "branch_local_activity_pressure" =>
        Enum.any?(
          @activity_map_fields ++ ~w(resource_pressure_activity_ids_by_direction),
          present?
        )
    }
  end

  defp fields(projection_summary) do
    Map.new(@count_fields, &{&1, summary_integer(projection_summary, &1)})
    |> Map.merge(Map.new(@map_fields, &{&1, Map.get(projection_summary, &1, %{})}))
    |> Map.merge(
      Map.new(
        @evidence_map_fields ++ @invalid_input_id_fields,
        &{&1, Map.get(projection_summary, &1)}
      )
    )
    |> Map.put(
      "resource_pressure_directions",
      Map.get(projection_summary, "resource_pressure_directions", [])
    )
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
