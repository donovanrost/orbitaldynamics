defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactContentionResolution.Report do
  @moduledoc false
  # Values read from one `contact_contention_resolution_report.v1`: its
  # recommendations, the selected and deferred contacts they name, their
  # directions and ground stations, and the station capacity those contacts
  # need. Explicit report fields are used when recommendations are absent.
  #
  # `status` is `:selected` or `:deferred`; capacity values also accept `:all`.

  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @stable_id_pattern ~r/^[A-Za-z0-9][A-Za-z0-9._:@-]*$/

  @direction_aliases %{
    "cmd" => "command",
    "commanding" => "command",
    "commands" => "command",
    "sband_command" => "command",
    "s_band_command" => "command",
    "uplink" => "uplink",
    "up" => "uplink",
    "up_link" => "uplink",
    "dl" => "downlink",
    "down" => "downlink",
    "downlinking" => "downlink",
    "downlink" => "downlink",
    "down_link" => "downlink",
    "tracking" => "tracking",
    "track" => "tracking",
    "track_ing" => "tracking",
    "tracking_pass" => "tracking",
    "health" => "health_check",
    "health_check" => "health_check",
    "healthcheck" => "health_check",
    "health_check_window" => "health_check",
    "contact" => "contact"
  }

  # A contact's required station capacity, as a fraction and then as a percent,
  # from the first of these fields that is numeric.
  @capacity_parents [nil, "throughput_model", "capacity_model", "activity_context"]
  @capacity_fraction_paths for parent <- @capacity_parents,
                               field <-
                                 ~w(required_capacity_fraction required_station_capacity_fraction station_capacity_requirement),
                               do: if(parent, do: [parent, field], else: field)
  @capacity_percent_paths for parent <- @capacity_parents,
                              field <-
                                ~w(required_capacity_percent required_station_capacity_percent station_capacity_requirement_percent),
                              do: if(parent, do: [parent, field], else: field)

  def recommendation_count(report) do
    case Map.get(report, "recommendations", []) do
      [] -> numeric_report_count(report, "recommendation_count")
      recommendations -> length(recommendations)
    end
  end

  def deferred_contact_count(report) do
    case Map.get(report, "recommendations", []) do
      [] ->
        case numeric_report_count(report, "deferred_contact_count") do
          0 -> report |> Map.get("deferred_contact_ids", []) |> length()
          count -> count
        end

      recommendations ->
        recommendations
        |> Enum.map(&stringify_keys/1)
        |> Enum.map(&deferred_contacts/1)
        |> Enum.map(&length/1)
        |> Enum.sum()
    end
  end

  @doc "Counts of `row_field` (`resolution_status` or `selection_reason`) values."
  def row_value_counts(report, row_field) do
    case Map.get(report, "recommendations", []) do
      [] ->
        Map.get(report, row_field <> "_counts")

      recommendations ->
        recommendations
        |> Enum.map(&stringify_keys/1)
        |> Enum.map(&Map.get(&1, row_field))
        |> count_values()
    end
  end

  def direction_counts(report) do
    case direction_contact_pairs(report) do
      [] -> report |> Map.get("direction_counts") |> normalize_direction_count_map()
      pairs -> pairs |> grouped_ids() |> id_counts()
    end
  end

  def contact_ids_by_direction(report) do
    case direction_contact_pairs(report) do
      [] -> report |> Map.get("contact_ids_by_direction") |> map_value_lists()
      pairs -> grouped_ids(pairs)
    end
  end

  def contact_ids(report, status) do
    case Map.get(report, "recommendations", []) do
      [] ->
        report
        |> Map.get("#{status}_contact_ids")
        |> List.wrap()
        |> sorted_non_empty_values()

      recommendations ->
        recommendations
        |> Enum.map(&stringify_keys/1)
        |> Enum.flat_map(&recommendation_contact_ids(&1, status))
        |> sorted_non_empty_values()
    end
  end

  def contact_ids_by_station(report, status) do
    case Map.get(report, "recommendations", []) do
      [] ->
        report
        |> Map.get("#{status}_contact_ids_by_ground_station")
        |> map_value_lists()

      recommendations ->
        recommendations
        |> Enum.map(&stringify_keys/1)
        |> Enum.flat_map(&station_contact_pairs(&1, status))
        |> grouped_ids()
    end
  end

  def required_action_counts(report) do
    case Map.get(report, "recommendations", []) do
      [] ->
        Map.get(report, "required_operator_action_counts") ||
          Map.get(report, "action_counts") ||
          report
          |> Map.get("required_operator_actions", [])
          |> List.wrap()
          |> count_values()

      recommendations ->
        recommendations
        |> Enum.map(&stringify_keys/1)
        |> Enum.flat_map(
          &List.flatten([&1["required_operator_action"], &1["required_operator_actions"]])
        )
        |> count_values()
    end
  end

  # Capacity pack

  @doc "Station capacity fraction needed by the `status` contacts."
  def required_fraction(report, status) do
    case capacity_demand_rows(report) do
      [] -> numeric_report_count(report, capacity_field(status))
      rows -> rows |> with_status(status) |> total_fraction()
    end
  end

  @doc "Station capacity fraction needed by the `status` contacts, per ground station."
  def required_fraction_by_station(report, status) do
    case capacity_demand_rows(report) do
      [] ->
        field = capacity_field(status) <> "_by_ground_station"
        Map.get(report, field) || Map.get(report, field <> "_id")

      rows ->
        rows |> with_status(status) |> fraction_by_station()
    end
  end

  defp capacity_field(:all), do: "capacity_pack_required_capacity_fraction"
  defp capacity_field(status), do: "capacity_pack_#{status}_required_capacity_fraction"

  defp with_status(rows, :all), do: rows
  defp with_status(rows, status), do: Enum.filter(rows, &(&1.status == status))

  defp total_fraction(rows) do
    rows
    |> Enum.map(& &1.required_capacity_fraction)
    |> Enum.filter(&is_number/1)
    |> case do
      [] -> nil
      values -> Enum.sum(values)
    end
  end

  defp fraction_by_station(rows) do
    Enum.reduce(rows, %{}, fn row, totals ->
      if row.ground_station_id in [nil, ""] do
        totals
      else
        Map.update(
          totals,
          row.ground_station_id,
          row.required_capacity_fraction,
          &(&1 + row.required_capacity_fraction)
        )
      end
    end)
  end

  defp capacity_demand_rows(report) do
    report
    |> Map.get("recommendations", [])
    |> Enum.flat_map(&recommendation_capacity_demand_rows/1)
  end

  defp recommendation_capacity_demand_rows(recommendation) do
    recommendation = stringify_keys(recommendation)
    candidates = source_contacts(recommendation)
    selected_contact_id = stable_id_or_nil(recommendation["selected_contact_id"])

    deferred_contact_ids =
      recommendation
      |> Map.get("deferred_contact_ids", [])
      |> List.wrap()
      |> Enum.map(&stable_id_or_nil/1)
      |> Enum.reject(&is_nil/1)
      |> MapSet.new()

    Enum.flat_map(candidates, fn contact ->
      contact_id =
        stable_id_or_nil(contact["id"]) ||
          stable_id_or_nil(contact["contact_id"]) ||
          stable_id_or_nil(contact["activity_id"])

      required_capacity_fraction = required_capacity_fraction(contact)

      cond do
        is_nil(contact_id) or is_nil(required_capacity_fraction) ->
          []

        contact_id == selected_contact_id ->
          [capacity_demand_row(contact, :selected, required_capacity_fraction)]

        MapSet.member?(deferred_contact_ids, contact_id) ->
          [capacity_demand_row(contact, :deferred, required_capacity_fraction)]

        true ->
          []
      end
    end)
  end

  defp capacity_demand_row(contact, status, required_capacity_fraction) do
    %{
      status: status,
      ground_station_id:
        stable_id_or_nil(contact["ground_station_id"]) || stable_id_or_nil(contact["station_id"]),
      required_capacity_fraction: required_capacity_fraction
    }
  end

  defp required_capacity_fraction(contact) do
    case contact |> first_number(@capacity_fraction_paths) |> numeric_value() do
      value when is_number(value) and value >= 0.0 and value <= 1.0 ->
        value

      _value ->
        case contact |> first_number(@capacity_percent_paths) |> numeric_value() do
          value when is_number(value) and value >= 0.0 and value <= 100.0 -> value / 100.0
          _value -> nil
        end
    end
  end

  defp first_number(row, paths) do
    Enum.find_value(paths, fn
      path when is_list(path) -> row |> get_in(path) |> numeric_value()
      path -> row |> Map.get(path) |> numeric_value()
    end)
  end

  # Recommendation rows

  defp recommendation_contact_ids(recommendation, :selected),
    do: [stable_id_or_nil(recommendation["selected_contact_id"])]

  defp recommendation_contact_ids(recommendation, :deferred) do
    recommendation
    |> Map.get("deferred_contact_ids", [])
    |> List.wrap()
    |> Enum.map(&stable_id_or_nil/1)
  end

  defp station_contact_pairs(recommendation, status) do
    recommendation
    |> recommendation_contact_ids(status)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.map(fn contact_id ->
      source_contact =
        recommendation
        |> source_contacts()
        |> Enum.find(&contact_match?(&1, contact_id))

      {station_id(recommendation, source_contact || %{}), contact_id}
    end)
  end

  defp deferred_contacts(recommendation) do
    recommendation = stringify_keys(recommendation)
    deferred_ids = Map.get(recommendation, "deferred_contact_ids", [])
    candidates = source_contacts(recommendation)

    contacts =
      deferred_ids
      |> List.wrap()
      |> Enum.map(&stable_id_or_nil/1)
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.map(fn contact_id ->
        contact =
          Enum.find(candidates, &contact_match?(&1, contact_id)) ||
            %{"id" => contact_id}

        contact
        |> stringify_keys()
        |> Map.put_new("id", contact_id)
      end)

    case contacts do
      [] ->
        case source_contact(recommendation) do
          %{} = contact -> [contact]
          _contact -> []
        end

      contacts ->
        contacts
    end
  end

  defp direction_contact_pairs(report) do
    report
    |> Map.get("recommendations", [])
    |> Enum.map(&stringify_keys/1)
    |> Enum.flat_map(&recommendation_direction_contact_pairs/1)
  end

  defp recommendation_direction_contact_pairs(recommendation) do
    selected_contact_id = stable_id_or_nil(recommendation["selected_contact_id"])

    deferred_contact_ids =
      recommendation
      |> Map.get("deferred_contact_ids", [])
      |> List.wrap()
      |> Enum.map(&stable_id_or_nil/1)
      |> Enum.reject(&is_nil/1)
      |> MapSet.new()

    pairs =
      recommendation
      |> source_contacts()
      |> Enum.map(&contact_direction_pair(&1, recommendation))
      |> Enum.filter(fn {_direction, contact_id} ->
        contact_id == selected_contact_id or MapSet.member?(deferred_contact_ids, contact_id)
      end)

    case pairs do
      [] ->
        # Every recommendation direction applies to each of its contacts.
        directions = recommendation_directions(recommendation)

        contact_ids =
          Enum.reject(
            [selected_contact_id] ++ MapSet.to_list(deferred_contact_ids),
            &(&1 in [nil, ""])
          )

        for direction <- directions, contact_id <- contact_ids, do: {direction, contact_id}

      pairs ->
        pairs
    end
    |> Enum.reject(fn {direction, contact_id} ->
      direction in [nil, ""] or contact_id in [nil, ""]
    end)
    |> Enum.uniq()
  end

  defp contact_direction_pair(contact, recommendation) do
    direction =
      [
        contact["direction"],
        contact["type"],
        contact["activity_type"],
        get_in(contact, ["activity_context", "direction"]),
        recommendation["direction"]
      ]
      |> Enum.map(&normalize_direction/1)
      |> Enum.find(&(&1 not in [nil, "", "mixed", "contact"]))

    contact_id =
      [
        contact["id"],
        contact["contact_id"],
        contact["activity_id"],
        contact["source_activity_id"],
        get_in(contact, ["activity_context", "contact_id"]),
        get_in(contact, ["activity_context", "id"])
      ]
      |> Enum.map(&stable_id_or_nil/1)
      |> Enum.find(&(&1 not in [nil, ""]))

    {direction, contact_id}
  end

  defp recommendation_directions(recommendation) do
    [recommendation["directions"], recommendation["direction"]]
    |> List.flatten()
    |> Enum.map(&normalize_direction/1)
    |> Enum.reject(&(&1 in [nil, "", "mixed", "contact"]))
    |> Enum.uniq()
  end

  defp source_contacts(recommendation) do
    [
      recommendation["source_contact_candidates"],
      recommendation["contact_candidates"],
      recommendation["source_contacts"],
      recommendation["contacts"]
    ]
    |> List.flatten()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&stringify_keys/1)
  end

  defp source_contact(recommendation) do
    cond do
      is_map(recommendation["source_contact"]) ->
        stringify_keys(recommendation["source_contact"])

      is_map(recommendation["contact_candidate"]) ->
        stringify_keys(recommendation["contact_candidate"])

      true ->
        %{}
    end
  end

  defp contact_match?(%{} = contact, contact_id) do
    [contact["id"], contact["contact_id"], contact["activity_id"], contact["source_activity_id"]]
    |> Enum.any?(&(stable_id_or_nil(&1) == contact_id))
  end

  defp station_id(recommendation, source_contact) do
    [
      source_contact["ground_station_id"],
      source_contact["station_id"],
      nested_station_id(source_contact),
      recommendation["ground_station_id"],
      recommendation["station_id"],
      nested_station_id(recommendation)
    ]
    |> Enum.find_value(&stable_id_or_nil/1)
  end

  defp nested_station_id(candidate) do
    [
      get_in(candidate, ["ground_station", "id"]),
      get_in(candidate, ["station", "id"]),
      get_in(candidate, ["station", "ground_station_id"]),
      get_in(candidate, ["ground_station", "ground_station_id"])
    ]
    |> Enum.find_value(&stable_id_or_nil/1)
  end

  # Value maps

  defp count_values(values) do
    values
    |> List.flatten()
    |> Enum.map(&normalize_count_token/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> non_empty_map()
  end

  defp grouped_ids(pairs) do
    pairs
    |> Enum.reject(fn {key, value} -> key in [nil, ""] or value in [nil, ""] end)
    |> Enum.group_by(fn {key, _value} -> to_string(key) end, fn {_key, value} -> value end)
    |> Map.new(fn {key, values} -> {key, sorted_non_empty_values(values)} end)
    |> non_empty_map()
  end

  defp id_counts(nil), do: nil
  defp id_counts(ids_by_key), do: Map.new(ids_by_key, fn {key, ids} -> {key, length(ids)} end)

  defp map_value_lists(%{} = value_map) do
    value_map
    |> Enum.reduce(%{}, fn {key, values}, acc ->
      case sorted_non_empty_values(List.wrap(values)) do
        nil -> acc
        values -> Map.put(acc, to_string(key), values)
      end
    end)
    |> non_empty_map()
  end

  defp map_value_lists(_value), do: nil

  defp normalize_direction_count_map(%{} = counts) do
    counts
    |> Enum.reduce(%{}, fn {direction, count}, acc ->
      case {normalize_direction(direction), numeric_value(count)} do
        {nil, _count} -> acc
        {_direction, nil} -> acc
        {direction, count} -> Map.update(acc, direction, trunc(count), &(&1 + trunc(count)))
      end
    end)
    |> non_empty_map()
  end

  defp normalize_direction_count_map(_counts), do: nil

  defp sorted_non_empty_values(values) do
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

  defp non_empty_map(nil), do: nil
  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map

  # Normalization

  defp numeric_report_count(report, field), do: numeric_value(Map.get(report, field)) || 0

  defp numeric_value(value), do: ValueEncoding.numeric_value(value)

  defp stringify_keys(value), do: ValueEncoding.stringify_keys(value)

  defp normalize_count_token(value) do
    case ValueEncoding.encode_value(value) do
      nil -> nil
      value when is_binary(value) -> value |> String.trim() |> String.downcase()
      value -> value
    end
  end

  defp stable_id_or_nil(nil), do: nil
  defp stable_id_or_nil("nil"), do: nil

  defp stable_id_or_nil(value) when is_binary(value),
    do: if(Regex.match?(@stable_id_pattern, value), do: value)

  defp stable_id_or_nil(value) when is_atom(value),
    do: value |> Atom.to_string() |> stable_id_or_nil()

  defp stable_id_or_nil(value) when is_integer(value),
    do: value |> Integer.to_string() |> stable_id_or_nil()

  defp stable_id_or_nil(_value), do: nil

  defp normalize_direction(direction) when direction in [nil, ""], do: nil

  defp normalize_direction(direction) do
    direction
    |> ValueEncoding.encode_value()
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
    |> case do
      token when is_map_key(@direction_aliases, token) -> Map.fetch!(@direction_aliases, token)
      "nil" -> nil
      "" -> nil
      value -> value
    end
  end
end
