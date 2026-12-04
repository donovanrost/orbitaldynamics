defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactIntent.Summary do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactIntent, as: ContactIds
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @station_feedback_maps ~w(
    station_calendar_status_counts cadence_import_status_counts policy_classification_counts
  )

  @capacity_pack_maps ~w(
    capacity_pack_required_capacity_fraction_by_ground_station
    capacity_pack_required_capacity_fraction_by_direction
    capacity_pack_required_capacity_fraction_by_direction_and_ground_station
    required_capacity_fraction_source_counts required_capacity_fraction_contact_ids_by_source
    capacity_pack_contact_ids_by_ground_station
  )

  @capacity_pack_direction_maps ~w(
    capacity_pack_contact_ids_by_direction
    capacity_pack_contact_ids_by_direction_and_ground_station
  )

  @direction_maps ~w(direction_counts contact_ids_by_direction)

  @map_fields @station_feedback_maps ++
                @capacity_pack_maps ++
                @capacity_pack_direction_maps ++
                ~w(contact_ids_by_ground_station contact_ids_by_direction_and_ground_station) ++
                @direction_maps

  # {flat contact-id maps, nested contact-id maps, direction-route field}
  @contact_ids {
    ~w(contact_ids_by_direction contact_ids_by_ground_station_id contact_ids_by_ground_station),
    ~w(contact_ids_by_direction_and_ground_station_id contact_ids_by_direction_and_ground_station),
    "contact_ids"
  }

  @capacity_pack_contact_ids {
    ~w(capacity_pack_contact_ids_by_direction capacity_pack_contact_ids_by_ground_station_id
       capacity_pack_contact_ids_by_ground_station required_capacity_fraction_contact_ids_by_source),
    ~w(capacity_pack_contact_ids_by_direction_and_ground_station_id
       capacity_pack_contact_ids_by_direction_and_ground_station),
    "capacity_pack_contact_ids"
  }

  def summary(intent_summary, summary_source, replay_scope) do
    fields =
      @map_fields
      |> Map.new(&{&1, Map.get(intent_summary, &1, %{})})
      |> Map.merge(%{
        "station_feedback_count" => summary_integer(intent_summary, "station_feedback_count"),
        "capacity_pack_required_contact_count" =>
          contact_count(
            intent_summary,
            @capacity_pack_contact_ids,
            "capacity_pack_required_contact_count"
          ),
        "capacity_pack_required_capacity_fraction" =>
          ValueEncoding.numeric_value(
            Map.get(intent_summary, "capacity_pack_required_capacity_fraction")
          ) || 0.0,
        "directions" => Map.get(intent_summary, "directions", []),
        "direction_routing" =>
          intent_summary |> Map.get("direction_routing", %{}) |> normalize_direction_routing()
      })

    %{
      "model" => "artifact_only_candidate_refresh_contact_intent_replay_summary",
      "source" => summary_source,
      "contract" => source_report_summary_contract(intent_summary, "contact_intent.v1"),
      "source_report_count" => summary_integer(intent_summary, "count"),
      "source_report_row_count" => contact_count(intent_summary, @contact_ids, "row_count"),
      "source_report_paths" => Map.get(intent_summary, "paths", []),
      "trust_boundary_status" => Map.get(intent_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(intent_summary, "trust_boundaries", []),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_contact_intent_replay_summary",
        "contact_generation" => "not_performed_by_summary",
        "contact_allocation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_contact_intent_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> Map.merge(pressure(fields))
    |> ValueEncoding.compact_nil_values()
  end

  defp pressure(fields) do
    field = &Map.fetch!(fields, &1)
    present? = &(map_size(field.(&1)) > 0)
    station_feedback_count = field.("station_feedback_count")
    required_contact_count = field.("capacity_pack_required_contact_count")
    required_capacity? = field.("capacity_pack_required_capacity_fraction") > 0.0

    %{
      "branch_local_contact_intent_pressure" =>
        station_feedback_count + required_contact_count > 0 or
          Enum.any?(@station_feedback_maps, present?) or required_capacity? or
          Enum.any?(
            @capacity_pack_maps ++
              ["contact_ids_by_ground_station"] ++
              @capacity_pack_direction_maps ++ ["contact_ids_by_direction_and_ground_station"],
            present?
          ) or length(List.wrap(field.("directions"))) > 0 or
          Enum.any?(@direction_maps ++ ["direction_routing"], present?),
      "branch_local_station_feedback_pressure" =>
        station_feedback_count > 0 or Enum.any?(@station_feedback_maps, present?),
      "branch_local_capacity_pack_pressure" =>
        required_contact_count > 0 or required_capacity? or
          Enum.any?(
            @capacity_pack_maps ++ @capacity_pack_direction_maps ++ ["direction_routing"],
            present?
          )
    }
  end

  defp contact_count(summary, {flat_fields, nested_fields, route_field}, fallback_field) do
    flat_maps = summary |> map_values(flat_fields)
    nested_maps = summary |> map_values(nested_fields)
    direction_routing = Map.get(summary, "direction_routing")

    cond do
      flat_maps != [] or nested_maps != [] ->
        flat_maps
        |> Enum.flat_map(&ContactIds.string_list_map_contact_ids/1)
        |> Kernel.++(Enum.flat_map(nested_maps, &ContactIds.nested_string_list_map_contact_ids/1))
        |> ContactIds.count_unique_contact_ids()

      is_map(direction_routing) ->
        direction_routing
        |> Map.values()
        |> Enum.flat_map(fn
          %{} = route -> route |> Map.get(route_field, []) |> list_value()
          _route -> []
        end)
        |> ContactIds.count_unique_contact_ids()

      true ->
        summary_integer(summary, fallback_field)
    end
  end

  defp map_values(summary, fields),
    do: fields |> Enum.map(&Map.get(summary, &1)) |> Enum.filter(&is_map/1)

  defp normalize_direction_routing(%{} = direction_routing) do
    Map.new(direction_routing, fn {direction, route} ->
      {direction, normalize_direction_route(route)}
    end)
  end

  defp normalize_direction_routing(_direction_routing), do: %{}

  defp normalize_direction_route(%{} = route) do
    Enum.reduce(~w(contact_ids capacity_pack_contact_ids ground_station_ids), route, fn
      field, route when is_map_key(route, field) ->
        Map.update!(route, field, fn
          %{} = empty_map when map_size(empty_map) == 0 -> []
          value -> value
        end)

      _field, route ->
        route
    end)
  end

  defp normalize_direction_route(route), do: route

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

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []
end
