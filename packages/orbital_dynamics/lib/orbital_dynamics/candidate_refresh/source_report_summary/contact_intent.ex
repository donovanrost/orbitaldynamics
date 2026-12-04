defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactIntent do
  @moduledoc false
  # Summarizes the contact intent inputs of a candidate refresh. Raw `contact_intent.v1`
  # intents and compact `contact_intent_summary.v1` summaries are summarized apart, and
  # the two summaries are then merged into one.

  alias __MODULE__.DirectionRouting
  alias __MODULE__.Report
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NormalizedToken
  alias OrbitalDynamics.Communications.ContactIntent, as: CommunicationsContactIntent

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_report_field_values: 2,
      merge_count_maps: 1,
      merge_nested_numeric_maps: 1,
      merge_nested_string_list_maps: 1,
      merge_numeric_maps: 1,
      merge_string_list_maps: 1,
      merge_string_lists: 1,
      numeric_report_count: 2,
      report_count: 1,
      sum_report_numeric_values: 2
    ]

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

  @merged_count_fields [
    {"count", :count},
    {"row_count", :count},
    {"source_summary_model_counts", :counts},
    {"source_summary_schema_contract_counts", :counts},
    {"source_artifact_type_counts", :counts},
    {"station_feedback_count", :count},
    {"station_calendar_status_counts", :counts},
    {"cadence_import_status_counts", :counts},
    {"policy_classification_counts", :counts},
    {"capacity_pack_required_contact_count", :count}
  ]

  # Fields are computed in the order the summary has always used, so malformed input
  # raises the same error as before.
  def report_input_summary(sources) do
    {summary_sources, intent_sources} =
      Enum.split_with(sources, fn {_path, source} -> contact_intent_summary?(source) end)

    [intent_summary(intent_sources), compact_summary(summary_sources)]
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> nil
      summaries -> merged_summary(summaries)
    end
  end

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

  defp contact_intent_summary?(%{} = summary) do
    schema_contract = Map.get(summary, "schema_contract") || Map.get(summary, :schema_contract)
    schema_contract == "contact_intent_summary.v1"
  end

  defp contact_intent_summary?(_summary), do: false

  ## Raw contact intents

  defp intent_summary([]), do: nil

  defp intent_summary(sources) do
    intents = Enum.map(sources, fn {_path, intent} -> intent end)

    base = %{
      "paths" => Enum.map(sources, fn {path, _intent} -> path end),
      "contract" => "contact_intent.v1",
      "count" => length(sources),
      "row_count" => length(sources)
    }

    demand = CommunicationsContactIntent.summary(intents)

    demand_fields =
      Map.new(@demand_fields, fn {key, field, normalization} ->
        {key, demand_value(demand[field], normalization)}
      end)

    base
    |> Map.merge(demand_fields)
    |> Map.merge(intent_direction_fields(intents, demand))
    |> Map.merge(intent_source_fields(intents))
    |> compact_map()
  end

  defp demand_value(value, :value), do: value
  defp demand_value(value, :value_lists), do: DirectionRouting.map_value_lists(value)

  defp demand_value(value, :nested_value_lists),
    do: DirectionRouting.nested_map_value_lists(value)

  defp intent_direction_fields(intents, demand) do
    contact_ids_by_direction = intents |> Report.direction_contact_pairs() |> ids_by_key()

    direction_counts =
      if contact_ids_by_direction,
        do: Map.new(contact_ids_by_direction, fn {key, ids} -> {key, length(ids)} end)

    %{
      "directions" => direction_keys(contact_ids_by_direction),
      "direction_counts" => direction_counts,
      "contact_ids_by_direction" => contact_ids_by_direction,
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
    }
  end

  defp intent_source_fields(intents) do
    station_states = Enum.map(intents, &Report.station_state/1)

    %{
      "station_feedback_count" => Enum.count(station_states, &is_map/1),
      "station_calendar_status_counts" =>
        station_states
        |> Enum.map(&(&1 && (&1["status"] || &1["availability"])))
        |> Enum.reject(&(&1 in [nil, ""]))
        |> Enum.frequencies(),
      "cadence_import_status_counts" => token_counts(intents, "cadence_import_status"),
      "policy_classification_counts" => token_counts(intents, "policy_classification")
    }
    |> Map.merge(trust_boundary_fields(intents))
  end

  defp ids_by_key(pairs) do
    pairs
    |> Enum.reject(fn {key, value} -> key in [nil, ""] or value in [nil, ""] end)
    |> Enum.group_by(fn {key, _value} -> to_string(key) end, fn {_key, value} -> value end)
    |> Map.new(fn {key, values} -> {key, sorted_strings(values)} end)
    |> non_empty_map()
  end

  defp direction_keys(%{} = contact_ids_by_direction),
    do: contact_ids_by_direction |> Map.keys() |> sorted_strings()

  defp direction_keys(_contact_ids_by_direction), do: nil

  defp sorted_strings(values) do
    values
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      values -> values
    end
  end

  # Unlike count_report_field_values/2, keeps an empty count map.
  defp token_counts(intents, field) do
    intents
    |> Enum.map(&(Map.get(&1, field) |> NormalizedToken.value()))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
  end

  ## Compact contact intent summaries

  defp compact_summary([]), do: nil

  defp compact_summary(sources) do
    summaries = Enum.map(sources, fn {_path, summary} -> Report.normalize_summary(summary) end)

    base = %{
      "paths" => Enum.map(sources, fn {path, _summary} -> path end),
      "contract" => contract(summaries),
      "count" => length(sources),
      "row_count" => summaries |> Enum.map(&contact_count/1) |> sum_count(),
      "station_feedback_count" => 0,
      "capacity_pack_required_contact_count" =>
        summaries |> Enum.map(&capacity_pack_contact_count/1) |> sum_count()
    }

    source_counts = %{
      "source_summary_model_counts" => count_report_field_values(summaries, "model"),
      "source_summary_schema_contract_counts" =>
        count_report_field_values(summaries, "schema_contract"),
      "source_artifact_type_counts" =>
        count_report_field_values(summaries, "source_artifact_type")
    }

    base =
      base
      |> Map.merge(source_counts)
      |> Map.merge(trust_boundary_fields(summaries))
      |> Map.merge(capacity_fields(summaries, :compact))

    contact_ids_by_direction = merge_field(summaries, "contact_ids_by_direction", :ids)
    direction_counts = string_list_map_counts(contact_ids_by_direction)

    base
    |> Map.merge(
      direction_fields(summaries, direction_counts, contact_ids_by_direction, :compact)
    )
    |> compact_map()
  end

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

  defp sum_count(counts), do: counts |> Enum.sum() |> report_count()

  # Counts the ids per key. Expects a map: a summary set without contact ids by
  # direction raises, as it always has.
  defp string_list_map_counts(list_map) do
    list_map
    |> Enum.map(fn {key, values} -> {key, length(list_values(values))} end)
    |> Enum.reject(fn {_key, count} -> count == 0 end)
    |> Map.new()
    |> non_empty_map()
  end

  ## Merging the raw and compact summaries

  defp merged_summary(summaries) do
    counts =
      Map.new(@merged_count_fields, fn {field, kind} ->
        {field, merge_field(summaries, field, kind)}
      end)

    base =
      %{"paths" => merge_field(summaries, "paths", :strings)}
      |> Map.merge(counts)
      |> Map.merge(%{
        "trust_boundary_status" => merged_trust_boundary_status(summaries),
        "trust_boundaries" => merge_field(summaries, "trust_boundaries", :strings)
      })
      |> Map.put("contract", contract(summaries))
      |> Map.merge(capacity_fields(summaries, :merged))

    direction_counts = merge_field(summaries, "direction_counts", :counts)
    contact_ids_by_direction = merge_field(summaries, "contact_ids_by_direction", :ids)

    base
    |> Map.merge(direction_fields(summaries, direction_counts, contact_ids_by_direction, :merged))
    |> compact_map()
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

  ## Shared by compact and merged summaries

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

  defp capacity_fields(summaries, source) do
    required = %{
      "capacity_pack_required_capacity_fraction" =>
        sum_report_numeric_values(
          summaries,
          &Map.get(&1, "capacity_pack_required_capacity_fraction")
        )
    }

    Map.merge(
      required,
      Map.new(@ground_station_capacity_fields, fn {key, kind, compact_field} ->
        {key, merge_field(summaries, source_field(source, key, compact_field), kind)}
      end)
    )
  end

  defp direction_fields(summaries, direction_counts, contact_ids_by_direction, source) do
    [required_by_station, contact_ids_by_station, capacity_contact_ids_by_station] =
      Enum.map(@direction_station_fields, fn {key, kind, compact_field} ->
        merge_field(summaries, source_field(source, key, compact_field), kind)
      end)

    capacity_contact_ids = merge_field(summaries, "capacity_pack_contact_ids_by_direction", :ids)

    required =
      merge_field(summaries, "capacity_pack_required_capacity_fraction_by_direction", :numeric)

    %{
      "capacity_pack_required_capacity_fraction_by_direction" => required,
      "capacity_pack_required_capacity_fraction_by_direction_and_ground_station" =>
        required_by_station,
      "capacity_pack_contact_ids_by_direction" => capacity_contact_ids,
      "capacity_pack_contact_ids_by_direction_and_ground_station" =>
        capacity_contact_ids_by_station,
      "contact_ids_by_direction_and_ground_station" => contact_ids_by_station,
      "direction_counts" => direction_counts,
      "contact_ids_by_direction" => contact_ids_by_direction,
      "directions" =>
        case merge_field(summaries, "directions", :strings) do
          nil -> direction_keys(contact_ids_by_direction)
          directions -> directions
        end,
      "direction_routing" =>
        DirectionRouting.build(
          direction_counts,
          contact_ids_by_direction,
          required,
          capacity_contact_ids,
          contact_ids_by_station,
          required_by_station,
          capacity_contact_ids_by_station
        )
    }
  end

  defp source_field(:compact, _key, compact_field), do: compact_field
  defp source_field(:merged, key, _compact_field), do: key

  defp merge_field(summaries, field, :count) do
    summaries
    |> Enum.map(&numeric_report_count(&1, field))
    |> sum_count()
  end

  defp merge_field(summaries, field, kind) do
    values = Enum.map(summaries, &Map.get(&1, field))

    case kind do
      :counts -> merge_count_maps(values)
      :numeric -> merge_numeric_maps(values)
      :ids -> merge_string_list_maps(values)
      :strings -> merge_string_lists(values)
      :nested_numeric -> merge_nested_numeric_maps(values)
      :nested_ids -> merge_nested_string_list_maps(values)
    end
  end

  defp trust_boundary_fields(inputs) do
    trust_boundaries =
      inputs
      |> Enum.map(&Report.trust_boundary/1)
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.uniq()
      |> Enum.sort()

    %{
      "trust_boundary_status" => if(trust_boundaries == [], do: "missing", else: "declared"),
      "trust_boundaries" => trust_boundaries
    }
  end

  defp list_values(values) when is_list(values), do: values
  defp list_values(_values), do: []

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
