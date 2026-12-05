defmodule OrbitalDynamics.CampaignPlanner.ScoreTermIdentifiers do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ObjectivePressureContexts
  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.ValueEncoding

  def entity_id(%{} = entity, keys) do
    entity = Encoding.stringify_keys(entity)

    keys
    |> Enum.map(&Map.get(entity, &1))
    |> Enum.find(&ScalarValues.stable_id_string?(&1))
  end

  def entity_id(_entity, _keys), do: nil

  def target_ids(values) when is_list(values) do
    Enum.flat_map(values, &target_ids(&1))
  end

  def target_ids(%{} = target) do
    target = Encoding.stringify_keys(target)
    [Map.get(target, "target_id") || Map.get(target, "id")]
  end

  def target_ids(value), do: [encode_value(value)]

  def first_stable_activity_id(values) do
    values
    |> Enum.flat_map(&activity_id_values(&1))
    |> Enum.find(&ScalarValues.stable_id_string?(&1))
  end

  def activity_id_values(values) when is_list(values) do
    Enum.flat_map(values, &activity_id_values(&1))
  end

  def activity_id_values(%{} = activity) do
    activity = Encoding.stringify_keys(activity)

    [
      activity["activity_id"],
      activity["source_activity_id"],
      activity["observation_activity_id"],
      activity["contact_id"],
      activity["downlink_activity_id"],
      activity["id"]
    ]
  end

  def activity_id_values(value), do: [encode_value(value)]

  def source_activity_ids(row) do
    [
      row["activity_ids"],
      row["activities"],
      row["source_activity_ids"],
      row["source_activity_id"],
      row["source_activity"],
      row["source_activities"],
      row["contact_ids"],
      row["contact_id"],
      row["contacts"],
      row["contact"],
      row["selected_contact_ids"],
      row["selected_contacts"],
      row["selected_contact"],
      row["observation_activity_ids"],
      row["observation_activity_id"],
      row["observations"],
      row["observation"],
      row["selected_observation_ids"],
      row["selected_observation_id"],
      row["selected_observations"],
      row["selected_observation"],
      row["candidate_observation_ids"],
      row["candidate_observation_id"],
      row["candidate_observations"],
      row["candidate_observation"],
      row["source_observation"],
      row["source_observations"],
      row["activity_id"]
    ]
    |> stable_activity_ids()
  end

  def source_activity_id(row) do
    [
      row["source_activity_id"],
      row["observation_activity_id"],
      row["selected_observation_id"],
      row["candidate_observation_id"],
      row["activity_id"]
    ]
    |> Enum.find(&ScalarValues.stable_id_string?(&1)) ||
      first_stable_activity_id([
        row["source_activity"],
        row["source_activities"],
        row["source_observation"],
        row["source_observations"],
        row["observation"],
        row["observations"],
        row["selected_observation"],
        row["selected_observations"],
        row["candidate_observation"],
        row["candidate_observations"],
        row["activity"],
        row["activities"]
      ]) ||
      row
      |> source_activity_ids()
      |> List.first()
  end

  def station_id(row) do
    [
      row["ground_station_id"],
      row["station_id"],
      entity_id(row["ground_station"], ["ground_station_id", "station_id", "id"]),
      entity_id(row["station"], ["ground_station_id", "station_id", "id"]),
      observation_context_value(row, ["ground_station_id", "station_id"]),
      observation_context_entity_id(
        row,
        ["ground_station", "station"],
        ["ground_station_id", "station_id", "id"]
      )
    ]
    |> Enum.find(&stable_id_string?(&1))
  end

  def scenario_id(row) do
    [
      row["scenario_id"],
      observation_context_value(
        row,
        [
          "scenario_id",
          "spacecraft_id",
          "satellite_id"
        ]
      ),
      row["spacecraft_id"],
      row["satellite_id"]
    ]
    |> Enum.find(&stable_id_string?(&1))
  end

  def spacecraft_id(row) do
    [
      row["spacecraft_id"],
      observation_context_value(
        row,
        [
          "spacecraft_id",
          "satellite_id",
          "scenario_id"
        ]
      ),
      row["satellite_id"],
      row["scenario_id"]
    ]
    |> Enum.find(&stable_id_string?(&1))
  end

  def primary_target_id(row) do
    [
      row["target_id"],
      entity_id(row["target"], ["target_id", "id"]),
      observation_context_value(row, ["target_id", "id"])
    ]
    |> Enum.find(&stable_id_string?(&1))
  end

  def collection_id(row) do
    [
      row["collection_id"],
      entity_id(row["collection"], ["collection_id", "id"]),
      pressure_collection_id(row)
    ]
    |> Enum.find(&stable_id_string?(&1))
  end

  def collection_ids(row) do
    [
      row["collection_ids"],
      row["collections"],
      observation_context_value(row, ["collection_ids", "collections"]),
      collection_id(row)
    ]
    |> stable_id_values(["collection_id", "id"])
  end

  def product_id(row) do
    [
      row["product_id"],
      row["data_product_id"],
      entity_id(row["product"], ["product_id", "data_product_id", "id"]),
      entity_id(row["data_product"], ["product_id", "data_product_id", "id"]),
      pressure_product_id(row)
    ]
    |> Enum.find(&stable_id_string?(&1))
  end

  def product_ids(row) do
    row
    |> product_id_candidates()
    |> Enum.flat_map(&product_id_values(&1))
    |> Enum.filter(&stable_id_string?(&1))
    |> Enum.uniq()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  def payload_id(row) do
    [
      row["payload_id"],
      entity_id(row["payload"], ["payload_id", "id"]),
      pressure_payload_id(row)
    ]
    |> Enum.find(&stable_id_string?(&1))
  end

  def payload_ids(row) do
    [
      row["payload_ids"],
      row["payloads"],
      observation_context_value(row, ["payload_ids", "payloads"]),
      payload_id(row)
    ]
    |> stable_id_values(["payload_id", "id"])
  end

  def instrument_id(row) do
    [
      row["instrument_id"],
      entity_id(row["instrument"], ["instrument_id", "id"]),
      pressure_instrument_id(row)
    ]
    |> Enum.find(&stable_id_string?(&1))
  end

  def instrument_ids(row) do
    [
      row["instrument_ids"],
      row["instruments"],
      observation_context_value(row, ["instrument_ids", "instruments"]),
      instrument_id(row)
    ]
    |> stable_id_values(["instrument_id", "id"])
  end

  def product_id_values(values) when is_list(values) do
    Enum.flat_map(values, &product_id_values(&1))
  end

  def product_id_values(%{} = product) do
    product = Encoding.stringify_keys(product)
    [product["product_id"] || product["data_product_id"] || product["id"]]
  end

  def product_id_values(value), do: [encode_value(value)]

  def stable_id_values(values, keys) do
    values
    |> Enum.flat_map(&stable_id_values_from_value(&1, keys))
    |> Enum.filter(&ScalarValues.stable_id_string?(&1))
    |> Enum.uniq()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  def stable_id_values_from_value(values, keys) when is_list(values) do
    Enum.flat_map(values, &stable_id_values_from_value(&1, keys))
  end

  def stable_id_values_from_value(%{} = entity, keys) do
    entity = Encoding.stringify_keys(entity)
    Enum.map(keys, &Map.get(entity, &1))
  end

  def stable_id_values_from_value(value, _keys), do: [encode_value(value)]

  defp stable_activity_ids(values) do
    values
    |> Enum.flat_map(&activity_id_values(&1))
    |> Enum.filter(&ScalarValues.stable_id_string?(&1))
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  defp product_id_candidates(row) do
    [
      row["product_ids"],
      row["data_product_ids"],
      row["products"],
      row["data_products"],
      observation_context_value(
        row,
        ["product_ids", "data_product_ids", "products", "data_products"]
      ),
      product_id(row)
    ]
  end

  defp observation_context_value(row, fields) do
    ObjectivePressureContexts.observation_context_value(
      row,
      fields
    )
  end

  defp observation_context_entity_id(row, fields, entity_keys) do
    ObjectivePressureContexts.observation_context_entity_id(
      row,
      fields,
      entity_keys
    )
  end

  defp pressure_collection_id(row) do
    [
      row["collection_id"],
      objective_pressure_entity_id(row["collection"], ["collection_id", "id"]),
      observation_context_value(row, ["collection_id"])
    ]
    |> Enum.find(&ScalarValues.stable_id_string?/1)
  end

  defp pressure_product_id(row) do
    [
      row["product_id"],
      row["data_product_id"],
      objective_pressure_entity_id(row["product"], ["product_id", "data_product_id", "id"]),
      objective_pressure_entity_id(row["data_product"], ["product_id", "data_product_id", "id"]),
      observation_context_value(row, ["product_id", "data_product_id"])
    ]
    |> Enum.find(&ScalarValues.stable_id_string?/1)
  end

  defp pressure_payload_id(row) do
    [
      row["payload_id"],
      objective_pressure_entity_id(row["payload"], ["payload_id", "id"]),
      observation_context_value(row, ["payload_id"])
    ]
    |> Enum.find(&ScalarValues.stable_id_string?/1)
  end

  defp pressure_instrument_id(row) do
    [
      row["instrument_id"],
      objective_pressure_entity_id(row["instrument"], ["instrument_id", "id"]),
      observation_context_value(row, ["instrument_id"])
    ]
    |> Enum.find(&ScalarValues.stable_id_string?/1)
  end

  defp objective_pressure_entity_id(%{} = entity, keys), do: entity_id(entity, keys)
  defp objective_pressure_entity_id(value, _keys), do: ValueEncoding.encode_value(value)

  defp stable_id_string?(value) do
    ScalarValues.stable_id_string?(value)
  end

  defp encode_value(value) do
    Encoding.encode_value(value)
  end
end
