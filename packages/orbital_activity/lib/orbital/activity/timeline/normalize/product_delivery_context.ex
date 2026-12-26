defmodule Orbital.Activity.Timeline.Normalize.ProductDeliveryContext do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  @inputs ~w(
    actual_data_volume_mb actual_delivered_at_s actual_delivery_at_s actual_downlink_at_s
    actual_downlink_mb actual_latency_s actual_storage_mb collection collection_end_s
    collection_ends_at_s collection_id data_product_id data_product_ids
    data_volume_completion_fraction data_volume_delta_mb data_volume_mb delivered_at_s
    delivered_data_mb delivery_due_at_s estimated_data_volume_mb estimated_downlink_mb
    estimated_storage_mb instrument instrument_id latency_delta_s latency_margin_s max_latency_s
    objective_id observation_ends_at_s observation_objective_ids observation_objective_type
    observed_ends_at_s payload payload_id planned_data_volume_mb planned_delivered_at_s
    planned_delivery_at_s planned_downlink_at_s planned_latency_s product_id product_ids
    received_at_s received_data_mb required_downlink_mb required_latency_s target_latency_s
    target_priority target_priority_objective_ids target_priority_objective_type
    target_priority_source
  ) |> Map.from_keys(true)

  def build(activity, stable_id_validation) do
    if Orbital.Activity.Timeline.Sparse.present?(activity, @inputs),
      do: project(activity, stable_id_validation),
      else: %{}
  end

  defp project(activity, stable_id_validation) do
    collection_ends_at_s = collection_ends_at_s(activity)
    planned_delivery_at_s = planned_delivery_at_s(activity)
    actual_delivery_at_s = actual_delivery_at_s(activity)
    max_latency_s = max_latency_s(activity)
    planned_latency_s = planned_latency_s(activity, collection_ends_at_s, planned_delivery_at_s)
    actual_latency_s = actual_latency_s(activity, collection_ends_at_s, actual_delivery_at_s)

    %{
      "collection_id" => first_value(activity, ["collection_id", "collection"]),
      "product_id" => first_value(activity, ["product_id", "data_product_id"]),
      "product_ids" =>
        first_value(activity, ["product_ids", "data_product_ids"])
        |> normalize_id_list(["id", "product_id", "data_product_id"], stable_id_validation),
      "payload_id" => first_value(activity, ["payload_id", "payload"]),
      "instrument_id" => first_value(activity, ["instrument_id", "instrument"]),
      "data_volume_mb" =>
        first_number(activity, [
          "data_volume_mb",
          "planned_data_volume_mb",
          "estimated_data_volume_mb",
          "estimated_storage_mb",
          "estimated_downlink_mb"
        ]),
      "planned_data_volume_mb" => planned_data_volume_mb(activity),
      "actual_data_volume_mb" => actual_data_volume_mb(activity),
      "data_volume_delta_mb" =>
        delta(actual_data_volume_mb(activity), planned_data_volume_mb(activity)),
      "data_volume_completion_fraction" =>
        completion_fraction(actual_data_volume_mb(activity), planned_data_volume_mb(activity)),
      "estimated_data_volume_mb" =>
        first_number(activity, [
          "estimated_data_volume_mb",
          "data_volume_mb",
          "planned_data_volume_mb"
        ]),
      "estimated_storage_mb" =>
        first_number(activity, [
          "estimated_storage_mb",
          "data_volume_mb",
          "planned_data_volume_mb"
        ]),
      "estimated_downlink_mb" => first_number(activity, ["estimated_downlink_mb"]),
      "required_downlink_mb" => first_number(activity, ["required_downlink_mb"]),
      "collection_ends_at_s" => collection_ends_at_s,
      "planned_delivery_at_s" => planned_delivery_at_s,
      "actual_delivery_at_s" => actual_delivery_at_s,
      "max_latency_s" => max_latency_s,
      "planned_latency_s" => planned_latency_s,
      "actual_latency_s" => actual_latency_s,
      "latency_delta_s" => delta(actual_latency_s, planned_latency_s),
      "latency_margin_s" => delta(max_latency_s, actual_latency_s || planned_latency_s),
      "target_priority" => first_number(activity, ["target_priority"]),
      "target_priority_source" => first_scalar_string(activity, ["target_priority_source"]),
      "target_priority_objective_ids" =>
        first_value(activity, ["target_priority_objective_ids", "observation_objective_ids"])
        |> normalize_id_list(["id", "objective_id"], stable_id_validation),
      "target_priority_objective_type" =>
        first_scalar_string(activity, [
          "target_priority_objective_type",
          "observation_objective_type"
        ])
    }
    |> Encoding.compact_map()
  end

  defp collection_ends_at_s(activity) do
    Orbital.Activity.Timeline.Normalize.DeliveryTimingPolicy.collection_ends_at_s(
      activity,
      &first_number/2
    )
  end

  defp planned_delivery_at_s(activity) do
    Orbital.Activity.Timeline.Normalize.DeliveryTimingPolicy.planned_delivery_at_s(
      activity,
      &first_number/2
    )
  end

  defp actual_delivery_at_s(activity) do
    Orbital.Activity.Timeline.Normalize.DeliveryTimingPolicy.actual_delivery_at_s(
      activity,
      &first_number/2
    )
  end

  defp max_latency_s(activity) do
    Orbital.Activity.Timeline.Normalize.DeliveryTimingPolicy.max_latency_s(
      activity,
      &first_number/2
    )
  end

  defp planned_latency_s(activity, collection_ends_at_s, planned_delivery_at_s) do
    Orbital.Activity.Timeline.Normalize.DeliveryTimingPolicy.planned_latency_s(
      activity,
      collection_ends_at_s,
      planned_delivery_at_s,
      &first_number/2,
      &delta/2
    )
  end

  defp actual_latency_s(activity, collection_ends_at_s, actual_delivery_at_s) do
    Orbital.Activity.Timeline.Normalize.DeliveryTimingPolicy.actual_latency_s(
      activity,
      collection_ends_at_s,
      actual_delivery_at_s,
      &first_number/2,
      &delta/2
    )
  end

  defp planned_data_volume_mb(activity) do
    first_number(activity, [
      "planned_data_volume_mb",
      "data_volume_mb",
      "estimated_data_volume_mb",
      "estimated_storage_mb",
      "estimated_downlink_mb"
    ])
  end

  defp actual_data_volume_mb(activity) do
    first_number(activity, [
      "actual_data_volume_mb",
      "actual_storage_mb",
      "actual_downlink_mb",
      "delivered_data_mb",
      "received_data_mb"
    ])
  end

  defp first_value(activity, keys) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_value(activity, keys)
  end

  defp first_number(activity, keys) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_number(
      activity,
      keys
    )
  end

  defp first_scalar_string(activity, keys) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_scalar_string(activity, keys)
  end

  defp normalize_id_list(value, map_keys, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.ReferenceIdPolicy.normalize(
      value,
      map_keys,
      &Orbital.Activity.Timeline.Rows.valid?(&1, stable_id_validation)
    )
  end

  defp delta(replacement, source) do
    Orbital.Activity.Timeline.Normalize.MetricCalculationPolicy.delta(replacement, source)
  end

  defp completion_fraction(actual, planned) do
    Orbital.Activity.Timeline.Normalize.MetricCalculationPolicy.completion_fraction(
      actual,
      planned
    )
  end
end
