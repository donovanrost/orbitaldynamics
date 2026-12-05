defmodule OrbitalDynamics.CampaignEvidence.Families.StationCalendar.Provenance do
  @moduledoc """
  The provenance stage of the family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  alias Orbital.Lineage.Project

  @source_count_maps ~w(
    source_summary_model_counts source_summary_schema_contract_counts source_artifact_type_counts
  )

  # Affected contacts and their direction routing.
  @direction_lists ~w(
    affected_contact_ids affected_station_calendar_entry_ids affected_station_reservation_ids
  )
  @direction_maps ~w(
    direction_counts contact_ids_by_direction station_calendar_entry_ids_by_direction
    station_reservation_ids_by_direction station_capacity_fractions_by_direction
  )

  # Reservations, capacity and status of the affected contacts' stations.
  @station_maps ~w(
    reserved_by_counts contact_ids_by_reserved_by station_calendar_entry_ids_by_reserved_by
    station_reservation_ids_by_reserved_by station_capacity_fractions_by_status
    station_capacity_fractions_by_ground_station station_capacity_fractions_by_availability
    contact_ids_by_status contact_ids_by_ground_station contact_ids_by_availability
    station_calendar_entry_ids_by_status station_calendar_entry_ids_by_ground_station
    station_calendar_entry_ids_by_availability station_reservation_ids_by_status
    station_reservation_ids_by_ground_station station_reservation_ids_by_availability
    station_calendar_status_counts affected_contact_ground_station_counts
    affected_contact_availability_counts
  )
  @station_lists ~w(station_reservation_expires_at_s station_capacity_fractions)
  @station_values ~w(earliest_station_reservation_expires_at_s minimum_station_capacity_fraction)
  @station_fields @station_maps ++ @station_lists ++ @station_values

  # Every station field except the ground station groupings of contacts, entries
  # and reservations signals station availability pressure.
  @station_availability_fields @station_fields --
                                 ~w(
                                   contact_ids_by_ground_station
                                   station_calendar_entry_ids_by_ground_station
                                   station_reservation_ids_by_ground_station
                                   affected_contact_ground_station_counts
                                 )

  # Precedence fields are kept only when non-empty.
  @precedence_maps ~w(
    precedence_review_status_counts applied_availability_counts overlap_availability_counts
    affected_contact_ids_by_applied_availability affected_contact_ids_by_overlap_availability
    reserved_under_higher_precedence_contact_ids_by_applied_availability
    reserved_under_higher_precedence_reservation_ids_by_status
    reserved_under_higher_precedence_reservation_ids_by_reserved_by
    reserved_under_higher_precedence_contact_ids_by_reservation_status
    reserved_under_higher_precedence_contact_ids_by_reserved_by
  )
  @precedence_lists ~w(
    reserved_under_higher_precedence_contact_ids reserved_under_higher_precedence_reservation_ids
  )

  # Provider calendar contention, in the order its pressure checks them.
  @contention_maps ~w(
    provider_counts ground_station_counts provider_entry_ids_by_provider
    provider_entry_ids_by_ground_station provider_ids_by_direction direction_counts
    group_ids_by_direction source_entry_ids_by_direction provider_entry_ids_by_direction
  )
  @contention_capacity_maps ~w(
    capacity_fractions_by_provider capacity_fractions_by_ground_station
    capacity_fractions_by_direction
  )
  @contention_lists ~w(group_ids source_entry_ids provider_entry_ids capacity_fractions)

  @list_route_fields [
    "contact_ids",
    "station_calendar_entry_ids",
    "station_reservation_ids",
    "station_capacity_fractions",
    "provider_contention_group_ids",
    "provider_contention_source_entry_ids",
    "provider_contention_provider_ids",
    "provider_contention_provider_entry_ids",
    "provider_contention_capacity_fractions"
  ]

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "station_calendar_report",
      name: "station_calendar",
      replay: %{
        contract: "station_calendar_report.v1",
        assumptions: [
          "station_calendar_mutation",
          "schedule_mutation",
          "candidate_selection",
          :import_approval
        ],
        steps: [{:merge, &fields/1}]
      },
      projection: %{
        prefix: "source_report_station_calendar_",
        branch: true,
        identity: true,
        flags: ~w(
          branch_local_station_calendar_pressure branch_local_affected_contact_pressure
          branch_local_provider_contention_pressure branch_local_station_availability_pressure
        ),
        fields:
          [
            {"affected_contact_count", :count},
            {"source_summary_model_counts", :merge_count_maps},
            {"source_summary_schema_contract_counts", :merge_count_maps},
            {"source_artifact_type_counts", :merge_count_maps}
          ] ++ contention_projection() ++ station_projection() ++ precedence_projection()
      }
    }
  end

  defp contention_projection do
    for {field, operation} <- [
          {"provider_entry_ids_by_provider", :merge_string_list_maps},
          {"provider_entry_ids_by_ground_station", :merge_string_list_maps},
          {"provider_counts", :merge_count_maps},
          {"ground_station_counts", :merge_count_maps},
          {"group_count", :count},
          {"group_ids", :merge_string_lists},
          {"source_entry_ids", :merge_string_lists},
          {"provider_entry_ids", :merge_string_lists},
          {"capacity_fractions", :merge_numeric_lists},
          {"minimum_capacity_fraction", :numeric_min},
          {"capacity_fractions_by_provider", :merge_numeric_list_maps},
          {"capacity_fractions_by_ground_station", :merge_numeric_list_maps},
          {"provider_ids_by_direction", :merge_string_list_maps},
          {"direction_counts", :merge_count_maps},
          {"group_ids_by_direction", :merge_string_list_maps},
          {"source_entry_ids_by_direction", :merge_string_list_maps},
          {"provider_entry_ids_by_direction", :merge_string_list_maps},
          {"capacity_fractions_by_direction", :merge_numeric_list_maps}
        ],
        field = "provider_calendar_contention_" <> field,
        do: {field, operation}
  end

  defp station_projection do
    [
      {"affected_contact_ids", :merge_string_lists},
      {"affected_station_calendar_entry_ids", :merge_string_lists},
      {"affected_station_reservation_ids", :merge_string_lists},
      {"direction_counts", :merge_count_maps},
      {"contact_ids_by_direction", :merge_string_list_maps},
      {"entry_ids_by_direction", :merge_string_list_maps,
       "station_calendar_entry_ids_by_direction"},
      {"reservation_ids_by_direction", :merge_string_list_maps,
       "station_reservation_ids_by_direction"},
      {"capacity_fractions_by_direction", :merge_numeric_list_maps,
       "station_capacity_fractions_by_direction"},
      {"direction_routing", :field},
      {"reserved_by_counts", :merge_count_maps},
      {"contact_ids_by_reserved_by", :merge_string_list_maps},
      {"entry_ids_by_reserved_by", :merge_string_list_maps,
       "station_calendar_entry_ids_by_reserved_by"},
      {"reservation_ids_by_reserved_by", :merge_string_list_maps,
       "station_reservation_ids_by_reserved_by"},
      {"reservation_expires_at_s", :merge_numeric_lists, "station_reservation_expires_at_s"},
      {"earliest_reservation_expires_at_s", :numeric_min,
       "earliest_station_reservation_expires_at_s"},
      {"capacity_fractions", :merge_numeric_lists, "station_capacity_fractions"},
      {"minimum_capacity_fraction", :numeric_min, "minimum_station_capacity_fraction"}
    ] ++
      for(
        {suffix, ids, operation} <- [
          {"capacity_fractions", "station_capacity_fractions", :merge_numeric_list_maps},
          {"entry_ids", "station_calendar_entry_ids", :merge_string_list_maps},
          {"reservation_ids", "station_reservation_ids", :merge_string_list_maps},
          {"contact_ids", "contact_ids", :merge_string_list_maps}
        ],
        grouping <- ~w(status ground_station availability),
        do: {"#{suffix}_by_#{grouping}", operation, "#{ids}_by_#{grouping}"}
      ) ++
      [
        {"status_counts", :merge_count_maps, "station_calendar_status_counts"},
        {"affected_contact_ground_station_counts", :merge_count_maps},
        {"affected_contact_availability_counts", :merge_count_maps}
      ]
  end

  defp precedence_projection do
    for {field, operation} <- [
          {"precedence_review_status_counts", :merge_count_maps},
          {"applied_availability_counts", :merge_count_maps},
          {"overlap_availability_counts", :merge_count_maps},
          {"affected_contact_ids_by_applied_availability", :merge_string_list_maps},
          {"affected_contact_ids_by_overlap_availability", :merge_string_list_maps},
          {"reserved_under_higher_precedence_contact_count", :count},
          {"reserved_under_higher_precedence_contact_ids", :merge_string_lists},
          {"reserved_under_higher_precedence_contact_ids_by_applied_availability",
           :merge_string_list_maps},
          {"reserved_under_higher_precedence_reservation_ids", :merge_string_lists},
          {"reserved_under_higher_precedence_reservation_ids_by_status", :merge_string_list_maps},
          {"reserved_under_higher_precedence_reservation_ids_by_reserved_by",
           :merge_string_list_maps},
          {"reserved_under_higher_precedence_contact_ids_by_reservation_status",
           :merge_string_list_maps},
          {"reserved_under_higher_precedence_contact_ids_by_reserved_by", :merge_string_list_maps}
        ],
        do: {field, operation}
  end

  defp fields(station_summary) do
    affected_contact_count = Project.integer(station_summary, "affected_contact_count")

    source_counts =
      Map.new(@source_count_maps, &{&1, station_summary |> Map.get(&1, %{}) |> non_empty_map()})

    station = station_fields(station_summary)
    precedence = precedence_fields(station_summary)
    contention = contention_fields(station_summary)
    direction = direction_fields(station_summary)

    station_pressure = Enum.any?(station, fn {_field, value} -> present?(value) end)

    station_availability_pressure =
      Enum.any?(@station_availability_fields, &present?(station[&1]))

    precedence_pressure =
      Enum.any?(precedence, fn {_field, value} -> precedence_present?(value) end)

    # Only the contention checks can raise (on a non-map contention field).
    contention_pressure = contention_pressure?(contention)

    affected_contact_direction_pressure =
      Enum.any?(@direction_lists ++ @direction_maps, &present?(direction[&1]))

    direction_pressure =
      affected_contact_direction_pressure or present?(direction["direction_routing"])

    %{
      "affected_contact_count" => affected_contact_count,
      "branch_local_station_calendar_pressure" =>
        affected_contact_count > 0 or contention_pressure or station_pressure or
          precedence_pressure or direction_pressure,
      "branch_local_affected_contact_pressure" =>
        affected_contact_count > 0 or station_pressure or precedence_pressure or
          affected_contact_direction_pressure,
      "branch_local_provider_contention_pressure" => contention_pressure,
      "branch_local_station_availability_pressure" =>
        station_availability_pressure or precedence_pressure or
          contention_availability_pressure?(contention)
    }
    |> Map.merge(source_counts)
    |> Map.merge(direction)
    |> Map.merge(station)
    |> Map.merge(precedence)
    |> Map.merge(contention)
  end

  defp station_fields(station_summary) do
    Map.new(@station_maps, &{&1, Map.get(station_summary, &1, %{})})
    |> Map.merge(Map.new(@station_lists, &{&1, Map.get(station_summary, &1, [])}))
    |> Map.merge(Map.new(@station_values, &{&1, Map.get(station_summary, &1)}))
  end

  defp direction_fields(station_summary) do
    Map.new(@direction_lists, &{&1, Map.get(station_summary, &1, [])})
    |> Map.merge(Map.new(@direction_maps, &{&1, Map.get(station_summary, &1, %{})}))
    |> Map.put(
      "direction_routing",
      station_summary |> Map.get("direction_routing", %{}) |> normalize_direction_routing()
    )
  end

  defp contention_fields(station_summary) do
    field = &("provider_calendar_contention_" <> &1)

    Map.new(
      @contention_maps ++ @contention_capacity_maps,
      &{field.(&1), Map.get(station_summary, field.(&1), %{})}
    )
    |> Map.merge(
      Map.new(@contention_lists, &{field.(&1), Map.get(station_summary, field.(&1), [])})
    )
    |> Map.put(
      field.("minimum_capacity_fraction"),
      Map.get(station_summary, field.("minimum_capacity_fraction"))
    )
    |> Map.put(field.("group_count"), Project.integer(station_summary, field.("group_count")))
  end

  defp precedence_fields(station_summary) do
    Map.new(@precedence_maps, &{&1, station_summary |> Map.get(&1, %{}) |> non_empty_map()})
    |> Map.merge(
      Map.new(@precedence_lists, &{&1, station_summary |> Map.get(&1, []) |> non_empty_list()})
    )
    |> Map.put(
      "reserved_under_higher_precedence_contact_count",
      case Project.integer(station_summary, "reserved_under_higher_precedence_contact_count") do
        count when count > 0 -> count
        _count -> nil
      end
    )
  end

  # `map_size/1` raises on a non-map contention field, as it always has; the checks
  # run in this order and stop at the first that holds.
  defp contention_pressure?(fields) do
    (fields["provider_calendar_contention_group_count"] || 0) > 0 or
      fields["provider_calendar_contention_group_ids"] != [] or
      fields["provider_calendar_contention_source_entry_ids"] != [] or
      fields["provider_calendar_contention_provider_entry_ids"] != [] or
      contention_availability_pressure?(fields) or
      Enum.any?(@contention_maps, &non_empty_contention_map?(fields, &1))
  end

  defp contention_availability_pressure?(fields) do
    fields["provider_calendar_contention_capacity_fractions"] != [] or
      not is_nil(fields["provider_calendar_contention_minimum_capacity_fraction"]) or
      Enum.any?(@contention_capacity_maps, &non_empty_contention_map?(fields, &1))
  end

  defp non_empty_contention_map?(fields, field),
    do: map_size(fields["provider_calendar_contention_" <> field] || %{}) > 0

  defp present?(value) when is_map(value), do: map_size(value) > 0
  defp present?(value) when is_list(value), do: value != []
  defp present?(nil), do: false
  defp present?(_value), do: true

  defp precedence_present?(value) when is_integer(value), do: value > 0
  defp precedence_present?(value), do: present?(value)

  defp normalize_direction_routing(%{} = direction_routing) do
    Map.new(direction_routing, fn {direction, route} -> {direction, normalize_route(route)} end)
  end

  defp normalize_direction_routing(_direction_routing), do: %{}

  defp normalize_route(%{} = route) do
    Enum.reduce(@list_route_fields, route, fn field, acc ->
      Map.update(acc, field, [], &normalize_route_list/1)
    end)
  end

  defp normalize_route(_route), do: %{}

  defp normalize_route_list(%{}), do: []
  defp normalize_route_list(values) when is_list(values), do: values
  defp normalize_route_list(nil), do: []
  defp normalize_route_list(value), do: [value]

  defp non_empty_list([]), do: nil
  defp non_empty_list(list), do: list

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
