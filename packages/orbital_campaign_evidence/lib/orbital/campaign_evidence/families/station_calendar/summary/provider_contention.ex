defmodule Orbital.CampaignEvidence.Families.StationCalendar.Summary.ProviderContention do
  @moduledoc false

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.Direction
  # Values read from the provider calendar contention groups of one station calendar
  # (or station reservation) report: their providers, ground stations, directions,
  # source calendar entries and capacity fractions.

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Counts
  alias Orbital.CampaignEvidence.Families.StationCalendar.Summary.Report
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Report, only: [nested_station_id: 1, normalize_number_list: 1]

  @source_entry_id_fields [
    "station_calendar_provider_entry_id",
    "provider_entry_id",
    "station_calendar_entry_id",
    "id"
  ]

  def provider_counts(report),
    do: report |> groups() |> Enum.flat_map(&group_provider_ids/1) |> Counts.encoded_values()

  def ground_station_counts(report),
    do: report |> groups() |> Enum.flat_map(&ground_station_ids/1) |> Counts.encoded_values()

  def direction_counts(report),
    do: report |> groups() |> Enum.flat_map(&(directions(&1) || [])) |> Counts.encoded_values()

  def group_ids(reports) do
    reports
    |> Enum.flat_map(fn report ->
      report
      |> groups()
      |> Enum.map(&(&1 |> stringify_keys() |> Map.get("id") |> stable_id_or_nil()))
    end)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  def source_entry_ids(reports) do
    reports
    |> Enum.flat_map(fn report ->
      report
      |> groups()
      |> Enum.flat_map(&(&1 |> stringify_keys() |> source_entries() |> source_entry_id_values()))
    end)
    |> stable_ids()
  end

  def provider_entry_ids(reports) do
    reports
    |> Enum.flat_map(fn report ->
      report |> groups() |> Enum.flat_map(&group_provider_entry_ids/1)
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  def capacity_fractions(reports) do
    reports
    |> Enum.flat_map(fn report ->
      report |> groups() |> Enum.flat_map(&group_capacity_fractions/1)
    end)
    |> normalize_number_list()
  end

  def capacity_fractions_by_provider(report),
    do: report |> groups() |> values_by(&group_provider_ids/1, &group_capacity_fractions/1)

  def capacity_fractions_by_ground_station(report),
    do: report |> groups() |> values_by(&ground_station_ids/1, &group_capacity_fractions/1)

  def provider_entry_ids_by_provider(report),
    do: report |> groups() |> values_by(&group_provider_ids/1, &group_provider_entry_ids/1)

  def provider_entry_ids_by_ground_station(report),
    do: report |> groups() |> values_by(&ground_station_ids/1, &group_provider_entry_ids/1)

  def group_ids_by_direction(report),
    do: report |> groups() |> values_by_direction(&group_id/1)

  def source_entry_ids_by_direction(report),
    do: report |> groups() |> values_by_direction(&group_source_entry_ids/1)

  def provider_entry_ids_by_direction(report),
    do: report |> groups() |> values_by_direction(&group_provider_entry_ids/1)

  def provider_ids_by_direction(report),
    do: report |> groups() |> values_by_direction(&group_provider_ids/1)

  def capacity_fractions_by_direction(report),
    do: report |> groups() |> values_by_direction(&group_capacity_fractions/1)

  defp groups(report), do: Map.get(report, "provider_calendar_contention_groups", [])

  # Each group's values are added under each of its keys; the values are read first.
  defp values_by(groups, key_fun, value_fun) do
    groups
    |> Enum.reduce(%{}, fn group, acc ->
      values = value_fun.(group)
      keys = key_fun.(group)
      add_values(acc, keys, values)
    end)
    |> non_empty_map()
  end

  # As `values_by/3` keyed by direction, but the directions are read first.
  defp values_by_direction(groups, value_fun) do
    groups
    |> Enum.reduce(%{}, fn group, acc ->
      directions = directions(group) || []
      values = value_fun.(group)
      add_values(acc, directions, values)
    end)
    |> non_empty_map()
  end

  defp add_values(acc, keys, values) when keys == [] or values == [], do: acc

  defp add_values(acc, keys, values) do
    Enum.reduce(keys, acc, fn key, acc ->
      Map.update(acc, key, values, &((&1 ++ values) |> Enum.uniq() |> Enum.sort()))
    end)
  end

  # Group values

  defp group_id(group) do
    group
    |> stringify_keys()
    |> Map.get("id")
    |> stable_id_or_nil()
    |> List.wrap()
    |> Enum.reject(&is_nil/1)
  end

  defp group_provider_ids(group) do
    group
    |> stringify_keys()
    |> Map.get("provider_ids")
    |> List.wrap()
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&ValueEncoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&stable_id_or_nil/1)
    |> Enum.reject(&is_nil/1)
  end

  defp ground_station_ids(%{} = group) do
    group = stringify_keys(group)

    group_station_id = stable_id_or_nil(group["ground_station_id"] || nested_station_id(group))

    source_station_ids =
      group
      |> source_entries()
      |> Enum.map(&stable_id_or_nil(&1["ground_station_id"] || nested_station_id(&1)))

    [group_station_id | source_station_ids]
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp ground_station_ids(_group), do: []

  defp group_source_entry_ids(group),
    do: group |> stringify_keys() |> source_entries() |> source_entry_id_values() |> stable_ids()

  defp group_provider_entry_ids(group) do
    group = stringify_keys(group)

    [
      group["provider_entry_ids"],
      group["station_calendar_provider_entry_ids"],
      group["provider_calendar_contention_provider_entry_ids"],
      group
      |> source_entries()
      |> Enum.flat_map(fn entry ->
        [
          entry["station_calendar_provider_entry_id"],
          entry["provider_entry_id"],
          entry["provider_entry_ids"]
        ]
      end)
    ]
    |> List.flatten()
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp group_capacity_fractions(group) do
    group
    |> stringify_keys()
    |> capacity_fraction()
    |> List.wrap()
    |> normalize_number_list()
    |> Kernel.||([])
  end

  # The smallest capacity fraction declared by the group or its source entries.
  defp capacity_fraction(group) do
    candidates =
      [group["capacity_fraction"], group["capacity_pack_capacity_fraction"]] ++
        (group["capacity_fractions"] |> List.wrap()) ++
        (group["capacity_pack_capacity_fractions"] |> List.wrap()) ++
        (group
         |> source_entries()
         |> Enum.map(&entry_capacity_fraction/1))

    candidates
    |> Enum.map(&ValueEncoding.numeric_value/1)
    |> Enum.filter(&is_number/1)
    |> case do
      [] -> nil
      fractions -> Enum.min(fractions)
    end
  end

  defp entry_capacity_fraction(%{} = entry) do
    entry = stringify_keys(entry)

    [
      entry["capacity_fraction"],
      entry["capacity_pack_capacity_fraction"],
      entry["available_capacity_fraction"],
      entry["station_capacity_fraction"],
      get_in(entry, ["source_station_calendar_entry", "capacity_fraction"]),
      get_in(entry, ["source_station_calendar_entry", "capacity_pack_capacity_fraction"])
    ]
    |> Enum.find_value(fn value ->
      case ValueEncoding.numeric_value(value) do
        value when is_number(value) and value >= 0.0 and value <= 1.0 -> value
        _value -> nil
      end
    end)
  end

  defp entry_capacity_fraction(_entry), do: nil

  # Read from the group as given (string keys only).
  defp directions(group) do
    [
      group["directions"],
      group["provider_calendar_contention_directions"],
      group["direction"],
      group["station_calendar_directions"],
      group
      |> source_entries()
      |> Enum.flat_map(&Report.station_directions/1)
    ]
    |> List.flatten()
    |> Enum.map(&ValueEncoding.encode_value/1)
    |> Enum.map(&Direction.normalize/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      directions -> directions
    end
  end

  defp source_entries(%{} = group) do
    [group["source_station_calendar_entries"], group["source_station_calendar_overlaps"]]
    |> List.flatten()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&stringify_keys/1)
  end

  defp source_entries(_group), do: []

  defp source_entry_id_values(entries),
    do: Enum.flat_map(entries, fn entry -> Enum.map(@source_entry_id_fields, &entry[&1]) end)

  defp stable_ids(values) do
    values
    |> Enum.map(&stable_id_or_nil/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp stable_id_or_nil(value), do: ValueEncoding.stable_id_or_nil(value)
  defp stringify_keys(value), do: ValueEncoding.stringify_keys(value)

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
