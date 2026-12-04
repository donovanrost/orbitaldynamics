defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.LinkCapacity.Summary do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @identifiers ~w(contact_ids source_window_ids station_calendar_entry_ids station_calendar_provider_entry_ids)

  @row_counts ~w(selected_shortfall_row_count actual_shortfall_row_count actual_throughput_row_count capacity_adjusted_throughput_row_count)
  @throughput_totals ~w(capacity_adjusted_throughput_mb_total selected_capacity_adjusted_throughput_mb_total unused_capacity_adjusted_throughput_mb_total)

  @capacity_adjusted_maps for grouping <- ~w(ground_station direction),
                              field <-
                                ~w(capacity_adjusted_throughput_mb selected_capacity_adjusted_throughput_mb unused_capacity_adjusted_throughput_mb),
                              do: "#{field}_by_#{grouping}"

  @requirement_status_id_maps Enum.map(@identifiers, &"#{&1}_by_requirement_status")
  @requirement_status_maps ["downlink_requirement_status_counts" | @requirement_status_id_maps]
  @actual_lists Enum.map(@identifiers, &"actual_throughput_#{&1}")
  @selected_lists Enum.map(@identifiers, &"selected_#{&1}")

  # Routing fields in pressure order; "directions" and the selected lists are lists.
  @routing_fields ~w(ground_station_counts direction_counts directions spacecraft_counts) ++
                    Enum.map(@identifiers, &"#{&1}_by_direction") ++
                    ["direction_routing"] ++
                    for(
                      grouping <- ~w(ground_station spacecraft),
                      ids <- @identifiers,
                      do: "#{ids}_by_#{grouping}"
                    ) ++ ["selected_contact_id_counts" | @selected_lists]

  @list_fields ["directions" | @selected_lists] ++ @actual_lists
  @map_fields (@routing_fields -- @list_fields) ++
                @capacity_adjusted_maps ++
                ["actual_throughput_contact_id_counts" | @requirement_status_maps]

  @relay_counts ~w(relay_route_count direct_downlink_route_count)
  @relay_lists ~w(relay_route_ids source_spacecraft_ids relay_spacecraft_ids ground_downlink_contact_ids)
  @relay_maps ~w(
    relay_custody_status_counts relay_latency_status_counts relay_risk_status_counts
    relay_route_ids_by_custody_status relay_route_ids_by_latency_status
    relay_route_ids_by_risk_status relay_route_ids_by_ground_station
  )

  def summary(link_summary, summary_source, replay_scope) do
    fields =
      Map.new(@row_counts, &{&1, summary_integer(link_summary, &1)})
      |> Map.merge(
        Map.new(@throughput_totals, &{&1, numeric_value(Map.get(link_summary, &1)) || 0.0})
      )
      |> Map.merge(Map.new(@map_fields, &{&1, Map.get(link_summary, &1, %{})}))
      |> Map.merge(Map.new(@list_fields, &{&1, Map.get(link_summary, &1, [])}))
      |> Map.merge(
        Map.new(@relay_counts, &{&1, non_zero_count(summary_integer(link_summary, &1))})
      )
      |> Map.merge(Map.new(@relay_lists ++ @relay_maps, &{&1, Map.get(link_summary, &1)}))

    capacity_adjusted_throughput_pressure = capacity_adjusted_pressure?(fields)

    %{
      "model" => "artifact_only_candidate_refresh_link_capacity_replay_summary",
      "source" => summary_source,
      "contract" => source_report_summary_contract(link_summary, "link_capacity_report.v1"),
      "source_report_count" => summary_integer(link_summary, "count"),
      "source_report_row_count" => summary_integer(link_summary, "row_count"),
      "source_report_paths" => Map.get(link_summary, "paths") || [],
      "trust_boundary_status" => Map.get(link_summary, "trust_boundary_status"),
      "trust_boundaries" => Map.get(link_summary, "trust_boundaries", []),
      "branch_local_link_capacity_pressure" =>
        throughput_pressure?(fields, capacity_adjusted_throughput_pressure) or
          routing_pressure?(fields) or relay_pressure?(fields) or
          capacity_adjusted_throughput_pressure,
      "branch_local_capacity_adjusted_throughput_pressure" =>
        capacity_adjusted_throughput_pressure,
      "branch_local_downlink_shortfall_pressure" => shortfall_pressure?(fields),
      "branch_local_actual_throughput_pressure" => actual_pressure?(fields),
      "assumptions" => %{
        "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
        "replay_scope" => replay_scope,
        "operator_authority" => "not_granted_by_link_capacity_replay_summary",
        "contact_allocation" => "not_performed_by_summary",
        "candidate_selection" => "not_performed_by_summary",
        "import_approval" => "not_granted_by_link_capacity_replay_summary",
        "cadence_write" => "not_performed_by_summary",
        "candidate_generation" => "not_performed_by_summary"
      }
    }
    |> Map.merge(fields)
    |> compact_map()
  end

  # Pressure checks run in their original order, and `or` stops at the first true
  # check, so malformed fields raise exactly where they always have.

  defp capacity_adjusted_pressure?(replay) do
    (replay["capacity_adjusted_throughput_row_count"] || 0) > 0 or
      Enum.any?(@throughput_totals, &((replay[&1] || 0.0) > 0.0)) or
      Enum.any?(@capacity_adjusted_maps, &present_map?(replay, &1))
  end

  defp shortfall_pressure?(replay) do
    (replay["selected_shortfall_row_count"] || 0) + (replay["actual_shortfall_row_count"] || 0) >
      0 or Enum.any?(@requirement_status_maps, &present_map?(replay, &1))
  end

  defp actual_pressure?(replay) do
    (replay["actual_throughput_row_count"] || 0) > 0 or
      present_map?(replay, "actual_throughput_contact_id_counts") or
      Enum.any?(@actual_lists, &(replay[&1] != [])) or
      Enum.any?(@requirement_status_id_maps, &actual_requirement_status?(replay[&1]))
  end

  defp throughput_pressure?(replay, capacity_adjusted_pressure) do
    Enum.sum(Enum.map(@row_counts, &(replay[&1] || 0))) > 0 or
      Enum.any?(@requirement_status_maps, &present_map?(replay, &1)) or
      present_map?(replay, "actual_throughput_contact_id_counts") or
      Enum.any?(@actual_lists, &(replay[&1] != [])) or
      capacity_adjusted_pressure
  end

  defp routing_pressure?(replay) do
    Enum.any?(@routing_fields, fn
      "directions" -> length(List.wrap(replay["directions"])) > 0
      field when field in @selected_lists -> replay[field] != []
      field -> present_map?(replay, field)
    end)
  end

  defp relay_pressure?(replay) do
    Enum.any?(@relay_counts, &((replay[&1] || 0) > 0)) or
      Enum.any?(@relay_lists, &(List.wrap(replay[&1]) != [])) or
      Enum.any?(@relay_maps, &(map_size(map_or_empty(replay[&1])) > 0))
  end

  defp present_map?(replay, field), do: map_size(replay[field] || %{}) > 0

  defp actual_requirement_status?(%{} = ids_by_status) do
    ids_by_status
    |> Map.keys()
    |> Enum.map(&normalized_token/1)
    |> Enum.any?(&String.starts_with?(&1 || "", "actual_"))
  end

  defp actual_requirement_status?(_value), do: false

  defp normalized_token(nil), do: nil

  defp normalized_token(value) do
    value
    |> to_string()
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
    |> String.trim("_")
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

  defp numeric_value(value), do: ValueEncoding.numeric_value(value)

  defp non_zero_count(count) when is_integer(count) and count > 0, do: count
  defp non_zero_count(_count), do: nil

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_value), do: %{}

  defp compact_map(map) when is_map(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
