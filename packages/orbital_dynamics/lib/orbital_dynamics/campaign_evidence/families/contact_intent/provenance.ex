defmodule OrbitalDynamics.CampaignEvidence.Families.ContactIntent.Provenance do
  @moduledoc """
  The provenance stage of the contact intent family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  alias Orbital.Lineage.Project
  alias OrbitalDynamics.CampaignEvidence.Families.ContactIntent.Summary, as: ContactIds

  @station_feedback_maps ~w(
    station_calendar_status_counts scheduler_handoff_status_counts policy_classification_counts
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
  @maps @station_feedback_maps ++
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

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "contact_intent",
      name: "contact_intent",
      replay: %{
        contract: "contact_intent.v2",
        assumptions: [
          "contact_generation",
          "contact_allocation",
          "candidate_selection",
          :import_approval
        ],
        steps: [
          {:copy,
           Enum.map(@maps, &{&1, :map}) ++
             [
               {"station_feedback_count", :integer},
               {"capacity_pack_required_capacity_fraction", :fraction},
               {"directions", :list}
             ]},
          {:fun,
           fn summary, _fields ->
             %{
               "source_report_row_count" => contact_count(summary, @contact_ids, "row_count"),
               "capacity_pack_required_contact_count" =>
                 contact_count(
                   summary,
                   @capacity_pack_contact_ids,
                   "capacity_pack_required_contact_count"
                 ),
               "direction_routing" =>
                 summary |> Map.get("direction_routing", %{}) |> normalize_direction_routing()
             }
           end}
        ],
        flags: [
          {:station_feedback,
           [{:positive, "station_feedback_count"}, {:any_nonempty_map, @station_feedback_maps}]},
          {:capacity_pack,
           [
             {:positive, "capacity_pack_required_contact_count"},
             {:positive, "capacity_pack_required_capacity_fraction"},
             {:any_nonempty_map,
              @capacity_pack_maps ++ @capacity_pack_direction_maps ++ ["direction_routing"]}
           ]},
          {"branch_local_contact_intent_pressure",
           [
             {:flag, :station_feedback},
             {:flag, :capacity_pack},
             {:any_nonempty_map,
              ~w(contact_ids_by_ground_station contact_ids_by_direction_and_ground_station) ++
                @direction_maps},
             {:nonempty_list, "directions"}
           ]},
          {"branch_local_station_feedback_pressure", [{:flag, :station_feedback}]},
          {"branch_local_capacity_pack_pressure", [{:flag, :capacity_pack}]}
        ]
      },
      projection: %{
        prefix: "source_report_contact_intent_",
        identity: true,
        flags: ~w(
          branch_local_contact_intent_pressure branch_local_station_feedback_pressure
          branch_local_capacity_pack_pressure
        ),
        fields: [
          {"capacity_pack_required_contact_count", :count},
          {"capacity_pack_required_capacity_fraction", :numeric_sum},
          {"required_capacity_fraction_source_counts", :merge_count_maps},
          {"required_capacity_fraction_contact_ids_by_source", :merge_string_list_maps},
          {"capacity_pack_contact_ids_by_ground_station", :merge_string_list_maps},
          {"capacity_pack_contact_ids_by_direction", :merge_string_list_maps},
          {"contact_ids_by_ground_station", :merge_string_list_maps},
          {"directions", :field},
          {"direction_counts", :merge_count_maps},
          {"contact_ids_by_direction", :merge_string_list_maps},
          {"direction_routing", :field},
          {"station_feedback_count", :count},
          {"station_calendar_status_counts", :merge_count_maps},
          {"scheduler_handoff_status_counts", :merge_count_maps},
          {"policy_classification_counts", :merge_count_maps},
          {"capacity_pack_required_capacity_fraction_by_ground_station", :merge_numeric_maps},
          {"capacity_pack_required_capacity_fraction_by_direction", :merge_numeric_maps},
          {"capacity_pack_required_capacity_fraction_by_direction_and_ground_station",
           :merge_nested_numeric_maps},
          {"capacity_pack_contact_ids_by_direction_and_ground_station",
           :merge_nested_string_list_maps},
          {"contact_ids_by_direction_and_ground_station", :merge_nested_string_list_maps}
        ]
      }
    }
  end

  # The distinct contact ids the summary's maps or direction routes name, else `fallback_field`.
  defp contact_count(summary, {flat_fields, nested_fields, route_field}, fallback_field) do
    flat_maps = map_values(summary, flat_fields)
    nested_maps = map_values(summary, nested_fields)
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
        Project.integer(summary, fallback_field)
    end
  end

  defp map_values(summary, fields),
    do: fields |> Enum.map(&Map.get(summary, &1)) |> Enum.filter(&is_map/1)

  defp normalize_direction_routing(%{} = routing),
    do: Map.new(routing, fn {direction, route} -> {direction, normalize_route(route)} end)

  defp normalize_direction_routing(_routing), do: %{}

  # An empty map stands for no ids in a route.
  defp normalize_route(%{} = route) do
    Enum.reduce(~w(contact_ids capacity_pack_contact_ids ground_station_ids), route, fn
      field, route when is_map_key(route, field) ->
        Map.update!(route, field, fn
          %{} = empty when map_size(empty) == 0 -> []
          value -> value
        end)

      _field, route ->
        route
    end)
  end

  defp normalize_route(route), do: route

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []
end
