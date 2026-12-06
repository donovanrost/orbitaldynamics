defmodule Orbital.Contacts.ContactPlanning.ContactIntent.SummarySpec.Checks do
  @moduledoc false

  alias Orbital.Contacts.Contracts.ContactIntentRoutingContracts

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]

  # Cross-field checks only: the spec derives types, enums, ranges, stable ids and the
  # producer-declared assumptions and model limits.
  def validate_summary(issues, path, summary) do
    station_contact_ids = Map.get(summary, "contact_ids_by_ground_station_id", %{})
    direction_contact_ids = Map.get(summary, "contact_ids_by_direction", %{}) || %{}
    capacity_station_ids = Map.get(summary, "capacity_pack_contact_ids_by_ground_station_id", %{})

    capacity_direction_ids =
      Map.get(summary, "capacity_pack_contact_ids_by_direction", %{}) || %{}

    direction_station_contact_ids =
      Map.get(summary, "contact_ids_by_direction_and_ground_station_id", %{}) || %{}

    capacity_direction_station_ids =
      Map.get(summary, "capacity_pack_contact_ids_by_direction_and_ground_station_id", %{}) || %{}

    source_counts = Map.get(summary, "required_capacity_fraction_source_counts", %{})

    station_capacity_totals =
      Map.get(summary, "capacity_pack_required_capacity_fraction_by_ground_station_id", %{})

    direction_capacity_totals =
      Map.get(summary, "capacity_pack_required_capacity_fraction_by_direction")

    direction_station_capacity_totals =
      Map.get(
        summary,
        "capacity_pack_required_capacity_fraction_by_direction_and_ground_station_id"
      )

    issues
    |> ContactIntentRoutingContracts.validate(
      path,
      Map.get(summary, "direction_routing"),
      summary
    )
    |> validate_summary_consistency(
      path,
      summary,
      station_contact_ids,
      direction_contact_ids,
      source_counts,
      capacity_station_ids,
      capacity_direction_ids,
      direction_station_contact_ids,
      capacity_direction_station_ids,
      station_capacity_totals,
      direction_capacity_totals,
      direction_station_capacity_totals
    )
    |> validate_source_id_counts(path, summary)
  end

  defp validate_summary_consistency(
         issues,
         path,
         summary,
         station_contact_ids,
         direction_contact_ids,
         source_counts,
         capacity_station_ids,
         capacity_direction_ids,
         direction_station_contact_ids,
         capacity_direction_station_ids,
         station_capacity_totals,
         direction_capacity_totals,
         direction_station_capacity_totals
       ) do
    issues
    |> expect_field_equals(
      path,
      summary,
      "contact_intent_count",
      stable_id_array_map_value_count(station_contact_ids),
      "must equal contact_ids_by_ground_station_id total"
    )
    |> expect_field_equals(
      path,
      summary,
      "contact_intent_count",
      stable_id_array_map_value_count(direction_contact_ids),
      "must equal contact_ids_by_direction total"
    )
    |> expect_field_equals(
      path,
      summary,
      "capacity_pack_required_contact_count",
      non_negative_integer_map_sum(source_counts),
      "must equal required_capacity_fraction_source_counts total"
    )
    |> expect_field_equals(
      path,
      summary,
      "capacity_pack_required_contact_count",
      stable_id_array_map_value_count(capacity_station_ids),
      "must equal capacity_pack_contact_ids_by_ground_station_id total"
    )
    |> expect_field_equals(
      path,
      summary,
      "capacity_pack_required_contact_count",
      stable_id_array_map_value_count(capacity_direction_ids),
      "must equal capacity_pack_contact_ids_by_direction total"
    )
    |> expect_field_equals(
      path,
      summary,
      "contact_intent_count",
      nested_stable_id_array_map_value_count(direction_station_contact_ids),
      "must equal contact_ids_by_direction_and_ground_station_id total"
    )
    |> expect_field_equals(
      path,
      summary,
      "capacity_pack_required_contact_count",
      nested_stable_id_array_map_value_count(capacity_direction_station_ids),
      "must equal capacity_pack_contact_ids_by_direction_and_ground_station_id total"
    )
    |> expect_field_equals(
      path,
      summary,
      "capacity_pack_required_capacity_fraction",
      numeric_map_sum(station_capacity_totals),
      "must equal capacity_pack_required_capacity_fraction_by_ground_station_id total"
    )
    |> expect_field_equals(
      path,
      summary,
      "capacity_pack_required_capacity_fraction",
      numeric_map_sum(direction_capacity_totals),
      "must equal capacity_pack_required_capacity_fraction_by_direction total"
    )
    |> expect_field_equals(
      path,
      summary,
      "capacity_pack_required_capacity_fraction",
      nested_numeric_map_sum(direction_station_capacity_totals),
      "must equal capacity_pack_required_capacity_fraction_by_direction_and_ground_station_id total"
    )
    |> expect_field_equals(
      path,
      summary,
      "ground_station_ids",
      sorted_map_keys(station_contact_ids),
      "must equal contact_ids_by_ground_station_id keys"
    )
    |> expect_field_equals(
      path,
      summary,
      "directions",
      sorted_map_keys(direction_contact_ids),
      "must equal contact_ids_by_direction keys"
    )
    |> expect_field_equals(
      path,
      summary,
      "direction_counts",
      stable_id_array_map_counts(direction_contact_ids),
      "must equal contact_ids_by_direction counts"
    )
    |> expect_field_equals(
      path,
      summary,
      "direction_routing",
      contact_intent_summary_direction_routing(summary),
      "must equal row-derived direction routing"
    )
  end

  defp validate_source_id_counts(issues, path, summary) do
    expected =
      case Map.get(summary, "required_capacity_fraction_contact_ids_by_source", %{}) do
        source_contact_ids when is_map(source_contact_ids) ->
          Map.new(source_contact_ids, fn {source, ids} -> {source, length(ids || [])} end)

        _source_contact_ids ->
          nil
      end

    expect_field_equals(
      issues,
      path,
      summary,
      "required_capacity_fraction_source_counts",
      expected,
      "must equal required_capacity_fraction_contact_ids_by_source counts"
    )
  end

  defp contact_intent_summary_direction_routing(summary) do
    contact_ids_by_direction = Map.get(summary, "contact_ids_by_direction", %{}) || %{}

    capacity_fraction_by_direction =
      Map.get(summary, "capacity_pack_required_capacity_fraction_by_direction", %{}) || %{}

    capacity_contact_ids_by_direction =
      Map.get(summary, "capacity_pack_contact_ids_by_direction", %{}) || %{}

    contact_ids_by_direction_and_station =
      Map.get(summary, "contact_ids_by_direction_and_ground_station_id", %{}) || %{}

    capacity_fraction_by_direction_and_station =
      Map.get(
        summary,
        "capacity_pack_required_capacity_fraction_by_direction_and_ground_station_id",
        %{}
      ) || %{}

    capacity_contact_ids_by_direction_and_station =
      Map.get(summary, "capacity_pack_contact_ids_by_direction_and_ground_station_id", %{}) || %{}

    [
      Map.keys(contact_ids_by_direction),
      Map.keys(capacity_fraction_by_direction),
      Map.keys(capacity_contact_ids_by_direction),
      Map.keys(contact_ids_by_direction_and_station),
      Map.keys(capacity_fraction_by_direction_and_station),
      Map.keys(capacity_contact_ids_by_direction_and_station)
    ]
    |> List.flatten()
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Map.new(fn direction ->
      route =
        %{
          "contact_count" => length(Map.get(contact_ids_by_direction, direction, [])),
          "contact_ids" => Map.get(contact_ids_by_direction, direction, []),
          "capacity_pack_required_capacity_fraction" =>
            Map.get(capacity_fraction_by_direction, direction),
          "capacity_pack_contact_ids" =>
            Map.get(capacity_contact_ids_by_direction, direction, []),
          "ground_station_ids" =>
            contact_ids_by_direction_and_station
            |> Map.get(direction, %{})
            |> Map.keys()
            |> Enum.sort(),
          "contact_ids_by_ground_station_id" =>
            Map.get(contact_ids_by_direction_and_station, direction, %{}),
          "capacity_pack_required_capacity_fraction_by_ground_station_id" =>
            Map.get(capacity_fraction_by_direction_and_station, direction, %{}),
          "capacity_pack_contact_ids_by_ground_station_id" =>
            Map.get(capacity_contact_ids_by_direction_and_station, direction, %{})
        }
        |> Enum.reject(fn
          {"capacity_pack_contact_ids", []} -> false
          {_key, value} when value in [nil, %{}, []] -> true
          _entry -> false
        end)
        |> Map.new()

      {direction, route}
    end)
  end

  defp non_negative_integer_map_sum(counts) when is_map(counts) do
    values = Map.values(counts)

    if Enum.all?(values, &(is_integer(&1) and &1 >= 0)),
      do: Enum.sum(values),
      else: nil
  end

  defp non_negative_integer_map_sum(_counts), do: nil

  defp numeric_map_sum(values) when is_map(values) do
    values = Map.values(values)

    if Enum.all?(values, &is_number/1),
      do: Enum.sum(values),
      else: nil
  end

  defp numeric_map_sum(_values), do: nil

  defp nested_numeric_map_sum(values) when is_map(values) do
    values
    |> Map.values()
    |> Enum.reduce_while(0.0, fn
      nested_values, total when is_map(nested_values) ->
        case numeric_map_sum(nested_values) do
          sum when is_number(sum) -> {:cont, total + sum}
          _sum -> {:halt, nil}
        end

      _nested_values, _total ->
        {:halt, nil}
    end)
  end

  defp nested_numeric_map_sum(_values), do: nil

  defp stable_id_array_map_value_count(values) when is_map(values) do
    values
    |> Map.values()
    |> Enum.reduce_while(0, fn
      ids, total when is_list(ids) -> {:cont, total + length(ids)}
      _ids, _total -> {:halt, nil}
    end)
  end

  defp stable_id_array_map_value_count(_values), do: nil

  defp nested_stable_id_array_map_value_count(values) when is_map(values) do
    values
    |> Map.values()
    |> Enum.reduce_while(0, fn
      nested_values, total when is_map(nested_values) ->
        case stable_id_array_map_value_count(nested_values) do
          count when is_integer(count) -> {:cont, total + count}
          _count -> {:halt, nil}
        end

      _nested_values, _total ->
        {:halt, nil}
    end)
  end

  defp nested_stable_id_array_map_value_count(_values), do: nil

  defp stable_id_array_map_counts(values) when is_map(values) do
    values
    |> Map.new(fn
      {key, ids} when is_list(ids) -> {key, length(ids)}
      {key, _ids} -> {key, nil}
    end)
  end

  defp stable_id_array_map_counts(_values), do: nil

  defp sorted_map_keys(values) when is_map(values) do
    values
    |> Map.keys()
    |> Enum.sort()
  end

  defp sorted_map_keys(_values), do: nil

  def station_capacity_value_path_assumptions do
    contact_intent_capabilities()
    |> Map.fetch!(:station_capacity_value_paths)
    |> capacity_value_path_assumptions()
  end

  def required_capacity_value_path_assumptions do
    contact_intent_capabilities()
    |> Map.fetch!(:required_capacity_value_paths)
    |> capacity_value_path_assumptions()
  end

  def required_capacity_fraction_source_values do
    contact_intent_capabilities()
    |> Map.fetch!(:required_capacity_fraction_source_values)
  end

  defp capacity_value_path_assumptions(paths) do
    Enum.map(paths, fn %{unit: unit, path: path} ->
      %{"unit" => Atom.to_string(unit), "path" => path}
    end)
  end

  defp contact_intent_capabilities,
    do: Orbital.Contacts.ContactPlanning.ContactIntent.capabilities()
end
