defmodule Orbital.CampaignEvidence.Families.ContactContention.Summary.Correlation do
  @moduledoc false
  # Keeps a contact contention report's count maps, id lists and direction routes only
  # when they correlate with the conflict group and invalid input counts it declares.
  # Shared by the summary, the replay summary and the communication pressure contracts.

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.Direction
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1, sorted_string_values: 1]

  # Correlates contact contention direction counts, contact ids by direction and contact
  # id counts with each other.

  def contact_ids_by_direction(direction_counts, contact_ids_by_direction, contact_id_counts) do
    positive_direction_counts = direction_counts(direction_counts)
    allowed_contact_ids = contact_id_counts |> positive_counts() |> Map.keys() |> MapSet.new()
    contact_ids_by_direction = normalize_direction_string_list_map(contact_ids_by_direction)

    positive_direction_counts
    |> Enum.reduce(%{}, fn {direction, count}, filtered ->
      contact_ids =
        contact_ids_by_direction
        |> Map.get(direction, [])
        |> Enum.filter(&MapSet.member?(allowed_contact_ids, &1))

      case contact_ids do
        [] -> filtered
        contact_ids when length(contact_ids) <= count -> Map.put(filtered, direction, contact_ids)
        _contact_ids -> filtered
      end
    end)
    |> non_empty_map()
  end

  def contact_id_counts(direction_counts, contact_ids_by_direction, contact_id_counts) do
    positive_direction_counts = direction_counts(direction_counts)

    allowed_contact_ids =
      direction_counts
      |> contact_ids_by_direction(contact_ids_by_direction, contact_id_counts)
      |> map_or_empty()
      |> Map.values()
      |> List.flatten()
      |> MapSet.new()

    correlated =
      contact_id_counts
      |> positive_counts()
      |> Map.take(MapSet.to_list(allowed_contact_ids))

    if Enum.sum(Map.values(correlated)) <= Enum.sum(Map.values(positive_direction_counts)),
      do: non_empty_map(correlated),
      else: nil
  end

  def positive_counts(%{} = counts) do
    Enum.reduce(counts, %{}, fn {key, count}, positive ->
      if is_integer(count) and count > 0 do
        Map.put(positive, to_string(key), count)
      else
        positive
      end
    end)
  end

  def positive_counts(_counts), do: %{}

  def direction_counts(%{} = counts) do
    Enum.reduce(counts, %{}, fn {direction, count}, normalized ->
      direction = canonical_direction(direction)

      if direction && is_integer(count) && count > 0,
        do: Map.update(normalized, direction, count, &(&1 + count)),
        else: normalized
    end)
  end

  def direction_counts(_counts), do: %{}

  def direction_counts_or_nil(counts) do
    counts
    |> direction_counts()
    |> non_empty_map()
  end

  def map_or_empty(%{} = map), do: map
  def map_or_empty(_map), do: %{}

  defp normalize_direction_string_list_map(%{} = values_by_key) do
    Enum.reduce(values_by_key, %{}, fn {key, values}, normalized ->
      direction = canonical_direction(key)

      values =
        values
        |> list_or_empty()
        |> Enum.reject(&(&1 in [nil, ""]))
        |> Enum.map(&to_string/1)
        |> Enum.uniq()
        |> Enum.sort()

      if is_nil(direction) or values == [],
        do: normalized,
        else:
          Map.update(normalized, direction, values, fn existing ->
            existing |> Kernel.++(values) |> Enum.uniq() |> Enum.sort()
          end)
    end)
  end

  defp normalize_direction_string_list_map(_values_by_key), do: %{}

  defp canonical_direction(direction) do
    direction
    |> Direction.normalize()
    |> case do
      direction when direction in [nil, "", "mixed", "contact"] -> nil
      direction -> ValueEncoding.stable_id_or_nil(direction)
    end
  end

  defp list_or_empty(values) when is_list(values), do: values
  defp list_or_empty(_values), do: []

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map

  # The ids, when there are exactly as many as the invalid input count.
  def invalid_input_ids(count, ids) when is_number(count) and count > 0 and is_list(ids) do
    ids = sorted_string_values(ids)
    if length(ids) == count, do: ids
  end

  def invalid_input_ids(_count, _ids), do: nil

  def ground_station_counts(resource_scope_counts, counts)
      when is_map(resource_scope_counts) and is_map(counts) do
    ground_station_scope_count = Map.get(resource_scope_counts, "ground_station")

    correlated =
      Enum.reduce(counts, %{}, fn {ground_station_id, count}, acc ->
        ground_station_id = ValueEncoding.stable_id_or_nil(ground_station_id)

        if ground_station_id && is_integer(count) && count > 0 do
          Map.update(acc, ground_station_id, count, &(&1 + count))
        else
          acc
        end
      end)

    if is_integer(ground_station_scope_count) and ground_station_scope_count > 0 and
         Enum.sum(Map.values(correlated)) <= ground_station_scope_count do
      non_empty_counts(correlated)
    end
  end

  def ground_station_counts(_resource_scope_counts, _counts), do: nil

  @canonical_scopes ["ground_station", "spacecraft"]

  def resource_scope_counts(conflict_group_count, counts)
      when is_number(conflict_group_count) and conflict_group_count > 0 and is_map(counts) do
    correlated =
      Enum.reduce(@canonical_scopes, %{}, fn scope, acc ->
        case Map.get(counts, scope) do
          count when is_integer(count) and count > 0 -> Map.put(acc, scope, count)
          _count -> acc
        end
      end)

    if Enum.sum(Map.values(correlated)) <= conflict_group_count,
      do: non_empty_counts(correlated),
      else: nil
  end

  def resource_scope_counts(_conflict_group_count, _counts), do: nil

  def canonical_scopes, do: @canonical_scopes

  # Keeps the review actions whose counts fit within the conflict group and invalid
  # contact input counts they review.
  def required_operator_action_counts(conflict_group_count, invalid_contact_input_count, counts)
      when is_map(counts) do
    [
      {"review_contact_contention", conflict_group_count},
      {"review_invalid_contact_contention_input", invalid_contact_input_count}
    ]
    |> Enum.reduce(%{}, fn {action, expected_count}, correlated ->
      count = Map.get(counts, action)

      if is_integer(count) and count > 0 and is_number(expected_count) and expected_count > 0 and
           count <= expected_count do
        Map.put(correlated, action, count)
      else
        correlated
      end
    end)
    |> non_empty_counts()
  end

  def required_operator_action_counts(
        _conflict_group_count,
        _invalid_contact_input_count,
        _counts
      ),
      do: nil

  def route_map(direction_counts, contact_ids_by_direction) do
    direction_counts = empty_map_if_nil(direction_counts)
    contact_ids_by_direction = empty_map_if_nil(contact_ids_by_direction)

    contact_ids_by_direction
    |> Map.keys()
    |> Enum.filter(&Map.has_key?(direction_counts, &1))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Map.new(fn direction ->
      route =
        %{
          "contact_count" => Map.get(direction_counts, direction),
          "contact_ids" => Map.get(contact_ids_by_direction, direction, [])
        }
        |> compact_map()

      {direction, route}
    end)
    |> non_empty_map()
  end

  defp empty_map_if_nil(%{} = map), do: map
  defp empty_map_if_nil(_map), do: %{}

  defp non_empty_counts(counts) when map_size(counts) == 0, do: nil
  defp non_empty_counts(counts), do: counts
end
