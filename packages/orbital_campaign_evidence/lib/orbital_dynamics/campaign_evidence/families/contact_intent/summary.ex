defmodule OrbitalDynamics.CampaignEvidence.Families.ContactIntent.Summary do
  @moduledoc """
  The summary declaration of the contact intent inputs of a candidate refresh (see
  `Orbital.Lineage.Summary`). Raw `contact_intent.v2` intents and compact
  `contact_intent_summary.v2` summaries are summarized apart (the two `parts`), and the two
  summaries are then merged into one. `__MODULE__.Report` reads one input and
  `__MODULE__.DirectionRouting` builds the routes per direction.
  """

  alias __MODULE__.DirectionRouting
  alias __MODULE__.Report
  alias Orbital.Lineage.Aggregate
  alias Orbital.Contacts.ContactPlanning.ContactIntent, as: CommunicationsContactIntent

  # Capacity pack demand copied from the raw intents' contact intent summary:
  # {summary field, demand field, normalization}.
  @demand_fields [
    {"capacity_pack_required_contact_count", "capacity_pack_required_contact_count", :value},
    {"capacity_pack_required_capacity_fraction", "capacity_pack_required_capacity_fraction",
     :value},
    {"capacity_pack_required_capacity_fraction_by_ground_station",
     "capacity_pack_required_capacity_fraction_by_ground_station_id", :value},
    {"capacity_pack_required_capacity_fraction_by_direction",
     "capacity_pack_required_capacity_fraction_by_direction", :value},
    {"capacity_pack_required_capacity_fraction_by_direction_and_ground_station",
     "capacity_pack_required_capacity_fraction_by_direction_and_ground_station_id", :value},
    {"required_capacity_fraction_source_counts", "required_capacity_fraction_source_counts",
     :value},
    {"required_capacity_fraction_contact_ids_by_source",
     "required_capacity_fraction_contact_ids_by_source", :value},
    {"capacity_pack_contact_ids_by_ground_station",
     "capacity_pack_contact_ids_by_ground_station_id", :value_lists},
    {"contact_ids_by_ground_station", "contact_ids_by_ground_station_id", :value_lists},
    {"capacity_pack_contact_ids_by_direction", "capacity_pack_contact_ids_by_direction",
     :value_lists},
    {"capacity_pack_contact_ids_by_direction_and_ground_station",
     "capacity_pack_contact_ids_by_direction_and_ground_station_id", :nested_value_lists},
    {"contact_ids_by_direction_and_ground_station",
     "contact_ids_by_direction_and_ground_station_id", :nested_value_lists}
  ]

  # Per-ground-station capacity maps: {summary field, merge, field in compact summaries}.
  # Merged input summaries carry them under the summary field. Kept in this order, which
  # is the order they have always been read in.
  @ground_station_capacity_fields [
    {"capacity_pack_contact_ids_by_ground_station", :ids,
     "capacity_pack_contact_ids_by_ground_station_id"},
    {"capacity_pack_required_capacity_fraction_by_ground_station", :numeric,
     "capacity_pack_required_capacity_fraction_by_ground_station_id"},
    {"contact_ids_by_ground_station", :ids, "contact_ids_by_ground_station_id"},
    {"required_capacity_fraction_contact_ids_by_source", :ids,
     "required_capacity_fraction_contact_ids_by_source"},
    {"required_capacity_fraction_source_counts", :counts,
     "required_capacity_fraction_source_counts"}
  ]

  # Per-direction-and-ground-station maps, as above.
  @direction_station_fields [
    {"capacity_pack_required_capacity_fraction_by_direction_and_ground_station", :nested_numeric,
     "capacity_pack_required_capacity_fraction_by_direction_and_ground_station_id"},
    {"contact_ids_by_direction_and_ground_station", :nested_ids,
     "contact_ids_by_direction_and_ground_station_id"},
    {"capacity_pack_contact_ids_by_direction_and_ground_station", :nested_ids,
     "capacity_pack_contact_ids_by_direction_and_ground_station_id"}
  ]

  # Contact id maps a compact summary may carry, by the count they back.
  @contact_id_fields %{
    flat: [
      "contact_ids_by_direction",
      "contact_ids_by_ground_station_id",
      "contact_ids_by_ground_station"
    ],
    nested: [
      "contact_ids_by_direction_and_ground_station_id",
      "contact_ids_by_direction_and_ground_station"
    ]
  }

  @capacity_pack_contact_id_fields %{
    flat: [
      "capacity_pack_contact_ids_by_direction",
      "capacity_pack_contact_ids_by_ground_station_id",
      "capacity_pack_contact_ids_by_ground_station",
      "required_capacity_fraction_contact_ids_by_source"
    ],
    nested: [
      "capacity_pack_contact_ids_by_direction_and_ground_station_id",
      "capacity_pack_contact_ids_by_direction_and_ground_station"
    ]
  }

  # Merge kind of each table kind.
  @merge_kinds %{
    ids: :string_lists,
    numeric: :numeric_maps,
    counts: :count_maps,
    nested_numeric: :nested_numeric_maps,
    nested_ids: :nested_string_lists
  }

  @merged_counts ~w(count row_count station_feedback_count capacity_pack_required_contact_count)
  @merged_count_maps ~w(
    source_summary_model_counts source_summary_schema_contract_counts source_artifact_type_counts
    station_calendar_status_counts scheduler_handoff_status_counts policy_classification_counts
  )

  @doc "The summary declaration."
  def declaration do
    %{
      parts: [{&(not summary?(&1)), intents()}, {&summary?/1, summaries()}],
      merge: merged()
    }
  end

  ## Raw contact intents

  defp intents do
    %{
      header: %{
        contract: {:constant, "contact_intent.v2"},
        trust: %{row: [], report: [{:fun, &Report.trust_boundary/1}]},
        counts: false
      },
      steps: [
        {:put, "row_count", &length/1},
        {:put, "demand", &CommunicationsContactIntent.summary/1},
        {:put, "contact_ids_by_direction",
         &(&1 |> Report.direction_contact_pairs() |> ids_by_key())},
        {:put, "station_feedback_count",
         &Enum.count(station_states(&1), fn state -> is_map(state) end)},
        {:put, "station_calendar_status_counts",
         fn intents ->
           intents
           |> station_states()
           |> Enum.map(&(&1 && (&1["status"] || &1["availability"])))
           |> Enum.reject(&(&1 in [nil, ""]))
           |> Enum.frequencies()
         end},
        {:fields,
         [
           {"scheduler_handoff_status_counts", :count_maps, {:token, "scheduler_handoff_status"}},
           {"policy_classification_counts", :count_maps, {:token, "policy_classification"}}
         ]},
        {:merge, &demand_fields/1},
        {:acc, &Map.delete(&1, "demand")}
      ]
    }
  end

  defp station_states(intents), do: Enum.map(intents, &Report.station_state/1)

  # The demand the intents record, and the routes per direction it feeds.
  defp demand_fields(%{"demand" => demand} = fields) do
    contact_ids_by_direction = fields["contact_ids_by_direction"]

    direction_counts =
      if contact_ids_by_direction,
        do: Map.new(contact_ids_by_direction, fn {key, ids} -> {key, length(ids)} end)

    @demand_fields
    |> Map.new(fn {key, field, normalization} ->
      {key, demand_value(demand[field], normalization)}
    end)
    |> Map.merge(%{
      "directions" => direction_keys(contact_ids_by_direction),
      "direction_counts" => direction_counts,
      "direction_routing" =>
        DirectionRouting.build(
          direction_counts,
          contact_ids_by_direction,
          demand["capacity_pack_required_capacity_fraction_by_direction"],
          demand["capacity_pack_contact_ids_by_direction"],
          demand["contact_ids_by_direction_and_ground_station_id"],
          demand["capacity_pack_required_capacity_fraction_by_direction_and_ground_station_id"],
          demand["capacity_pack_contact_ids_by_direction_and_ground_station_id"]
        )
    })
  end

  defp demand_value(value, :value), do: value
  defp demand_value(value, :value_lists), do: DirectionRouting.map_value_lists(value)

  defp demand_value(value, :nested_value_lists),
    do: DirectionRouting.nested_map_value_lists(value)

  defp ids_by_key(pairs) do
    pairs
    |> Enum.reject(fn {key, value} -> key in [nil, ""] or value in [nil, ""] end)
    |> Enum.group_by(fn {key, _value} -> to_string(key) end, fn {_key, value} -> value end)
    |> Map.new(fn {key, values} -> {key, Aggregate.strings([values])} end)
    |> Map.reject(fn {_key, values} -> is_nil(values) end)
    |> case do
      ids when map_size(ids) == 0 -> nil
      ids -> ids
    end
  end

  defp direction_keys(%{} = contact_ids_by_direction),
    do: contact_ids_by_direction |> Map.keys() |> Aggregate.strings()

  defp direction_keys(_contact_ids_by_direction), do: nil

  ## Compact contact intent summaries

  defp summaries do
    %{
      prepare: &Report.normalize_summary/1,
      header: %{
        contract: {:constant, nil},
        trust: %{row: [], report: [{:fun, &Report.trust_boundary/1}]},
        counts: false
      },
      steps: [
        {:put, "contract", &contract/1},
        {:put, "station_feedback_count", fn _summaries -> 0 end},
        {:fields,
         [
           {"row_count", :sum_count, &contact_count/1},
           {"capacity_pack_required_contact_count", :sum_count, &capacity_pack_contact_count/1},
           {"source_summary_model_counts", :count_maps, {:token, "model"}},
           {"source_summary_schema_contract_counts", :count_maps, {:token, "schema_contract"}},
           {"source_artifact_type_counts", :count_maps, {:token, "source_artifact_type"}}
         ] ++ capacity_fields(:compact)},
        {:merge, &direction_fields(&1, :compact)}
      ]
    }
  end

  # Summed and merged fields the raw and the compact summaries share, read from `source` fields.
  defp capacity_fields(source) do
    [
      {"capacity_pack_required_capacity_fraction", :sum_number,
       "capacity_pack_required_capacity_fraction"}
    ] ++
      for(
        {key, kind, compact_field} <- @ground_station_capacity_fields ++ @direction_station_fields,
        do: {key, Map.fetch!(@merge_kinds, kind), source_field(source, key, compact_field)}
      ) ++
      [
        {"capacity_pack_required_capacity_fraction_by_direction", :numeric_maps,
         "capacity_pack_required_capacity_fraction_by_direction"},
        {"capacity_pack_contact_ids_by_direction", :string_lists,
         "capacity_pack_contact_ids_by_direction"},
        {"contact_ids_by_direction", :string_lists, "contact_ids_by_direction"},
        {"directions", :strings, "directions"}
      ]
  end

  defp source_field(:compact, _key, compact_field), do: compact_field
  defp source_field(:merged, key, _compact_field), do: key

  # The direction counts (those of the ids by direction in a compact summary) and the routes
  # per direction, from the merged maps.
  defp direction_fields(fields, source) do
    contact_ids_by_direction = fields["contact_ids_by_direction"]

    direction_counts =
      if source == :compact,
        do: string_list_map_counts(contact_ids_by_direction),
        else: fields["direction_counts"]

    %{
      "direction_counts" => direction_counts,
      "directions" => fields["directions"] || direction_keys(contact_ids_by_direction),
      "direction_routing" =>
        DirectionRouting.build(
          direction_counts,
          contact_ids_by_direction,
          fields["capacity_pack_required_capacity_fraction_by_direction"],
          fields["capacity_pack_contact_ids_by_direction"],
          fields["contact_ids_by_direction_and_ground_station"],
          fields["capacity_pack_required_capacity_fraction_by_direction_and_ground_station"],
          fields["capacity_pack_contact_ids_by_direction_and_ground_station"]
        )
    }
  end

  ## Merging the raw and compact summaries

  defp merged do
    %{
      header: false,
      steps: [
        {:fields,
         [{"paths", :strings, "paths"}, {"trust_boundaries", :strings, "trust_boundaries"}] ++
           for(field <- @merged_counts, do: {field, :sum_count, field}) ++
           for(field <- @merged_count_maps, do: {field, :count_maps, field}) ++
           [{"direction_counts", :count_maps, "direction_counts"}] ++ capacity_fields(:merged)},
        {:put, "contract", &contract/1},
        {:put, "trust_boundary_status", &merged_trust_boundary_status/1},
        {:merge, &direction_fields(&1, :merged)}
      ]
    }
  end

  defp merged_trust_boundary_status(summaries) do
    summaries
    |> Enum.map(&Map.get(&1, "trust_boundary_status"))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> case do
      [] -> nil
      statuses -> if "declared" in statuses, do: "declared", else: Enum.min(statuses)
    end
  end

  # The contract the summaries name: the one, `nil` for none, the sorted ones joined by `+`.
  defp contract(summaries) do
    summaries
    |> Enum.map(&Map.get(&1, "contract", Map.get(&1, "schema_contract")))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      [] -> nil
      contracts -> Enum.join(Enum.sort(contracts), "+")
    end
  end

  ## Contact ids

  def string_list_map_contact_ids(%{} = contact_ids_by_group) do
    Enum.flat_map(contact_ids_by_group, fn {_group, contact_ids} -> list_values(contact_ids) end)
  end

  def string_list_map_contact_ids(_contact_ids_by_group), do: []

  def nested_string_list_map_contact_ids(%{} = contact_ids_by_outer_group) do
    Enum.flat_map(contact_ids_by_outer_group, fn
      {_outer_group, %{} = contact_ids_by_inner_group} ->
        string_list_map_contact_ids(contact_ids_by_inner_group)

      {_outer_group, _contact_ids_by_inner_group} ->
        []
    end)
  end

  def nested_string_list_map_contact_ids(_contact_ids_by_outer_group), do: []

  def count_unique_contact_ids(contact_ids) do
    contact_ids
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> length()
  end

  def summary?(%{} = summary) do
    schema_contract = Map.get(summary, "schema_contract") || Map.get(summary, :schema_contract)
    schema_contract == "contact_intent_summary.v2"
  end

  def summary?(_summary), do: false

  defp contact_count(summary) do
    case contact_id_count(summary, @contact_id_fields, "contact_ids") do
      nil -> declared_count(summary, "contact_intent_count")
      count -> count
    end
  end

  defp capacity_pack_contact_count(summary) do
    case contact_id_count(summary, @capacity_pack_contact_id_fields, "capacity_pack_contact_ids") do
      nil -> declared_count(summary, "capacity_pack_required_contact_count")
      count -> count
    end
  end

  # Unique contacts across the summary's contact id maps, or else across its direction
  # routes; nil when it has neither.
  defp contact_id_count(summary, fields, route_contact_ids_field) do
    flat_maps = present_maps(summary, fields.flat)
    nested_maps = present_maps(summary, fields.nested)

    if flat_maps != [] or nested_maps != [] do
      flat_maps
      |> Enum.flat_map(&string_list_map_contact_ids/1)
      |> Kernel.++(Enum.flat_map(nested_maps, &nested_string_list_map_contact_ids/1))
      |> count_unique_contact_ids()
    else
      case Map.get(summary, "direction_routing") do
        %{} = direction_routing ->
          direction_routing
          |> Map.values()
          |> Enum.flat_map(fn
            %{} = route -> route |> Map.get(route_contact_ids_field, []) |> list_values()
            _route -> []
          end)
          |> count_unique_contact_ids()

        _direction_routing ->
          nil
      end
    end
  end

  defp present_maps(summary, fields) do
    fields
    |> Enum.map(&Map.get(summary, &1))
    |> Enum.filter(&is_map/1)
  end

  defp declared_count(%{} = summary, field) do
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

  # Counts the ids per key.
  defp string_list_map_counts(nil), do: nil

  defp string_list_map_counts(list_map) do
    list_map
    |> Enum.map(fn {key, values} -> {key, length(list_values(values))} end)
    |> Enum.reject(fn {_key, count} -> count == 0 end)
    |> Map.new()
    |> non_empty_map()
  end

  defp list_values(values) when is_list(values), do: values
  defp list_values(_values), do: []

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
