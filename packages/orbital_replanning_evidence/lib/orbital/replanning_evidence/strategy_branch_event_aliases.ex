defmodule Orbital.ReplanningEvidence.StrategyBranchEventAliases do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.ReplanningEvidence.DegradedSpacecraftBranches.OperationalFeedback,
    as: BranchOperationalFeedback

  alias Orbital.CampaignEvidence.ScalarValues

  alias Orbital.CampaignEvidence.Feedback.Normalization

  def normalize(%{"type" => "resource_margin_pressure"} = event) do
    event = Normalization.normalize_resource_margin_aliases(event)

    field =
      canonical_resource_margin_field(event["resource_field"]) ||
        resource_margin_event_field(event)

    if field do
      event
      |> Map.put("resource_field", field)
      |> normalize_resource_margin_threshold_alias(field)
    else
      event
    end
  end

  def normalize(%{"type" => "resource_availability_constraint"} = event) do
    event = Normalization.normalize_resource_availability_aliases(event)

    field =
      canonical_resource_availability_field(event["resource_field"]) ||
        resource_availability_event_field(event)

    if field do
      event
      |> Map.put("resource_field", field)
      |> normalize_resource_availability_event_value(field)
    else
      event
    end
  end

  def normalize(%{"type" => "degraded_spacecraft"} = event) do
    event = Normalization.normalize_resource_availability_aliases(event)

    event
    |> Map.put("mode", degraded_event_mode(event))
    |> Map.put(
      "incompatible_activity_types",
      event
      |> degradation_activity_types()
      |> BranchOperationalFeedback.normalize_incompatible_activity_types()
    )
    |> Map.delete("suppressed_activity_types")
  end

  def normalize(%{"type" => "observation_success_feedback"} = event) do
    event
    |> normalize_observation_quality_event_fields()
    |> put_observation_success_factor_from_quality()
  end

  def normalize(event), do: event

  defp normalize_observation_quality_event_fields(event) do
    image_quality_score =
      first_numeric_field(
        event,
        [
          "image_quality_score",
          "product_quality_score",
          "quality_score"
        ]
      )

    image_quality_status =
      first_encoded_field(
        event,
        [
          "image_quality_status",
          "product_quality_status",
          "quality_status"
        ]
      )

    image_quality_source =
      first_encoded_field(
        event,
        [
          "image_quality_source",
          "product_quality_source",
          "quality_source"
        ]
      )

    cloud_cover_fraction =
      first_numeric_field(
        event,
        [
          "cloud_cover_fraction",
          "cloud_fraction",
          "cloud_cover"
        ]
      )

    blur_score =
      first_numeric_field(
        event,
        [
          "blur_score",
          "image_blur_score",
          "sharpness_loss_fraction"
        ]
      )

    event
    |> drop_fields([
      "product_quality_score",
      "quality_score",
      "product_quality_status",
      "quality_status",
      "product_quality_source",
      "quality_source",
      "cloud_fraction",
      "cloud_cover",
      "image_blur_score",
      "sharpness_loss_fraction"
    ])
    |> put_optional_number("image_quality_score", image_quality_score)
    |> put_optional_string("image_quality_status", image_quality_status)
    |> put_optional_string("image_quality_source", image_quality_source)
    |> put_optional_number("cloud_cover_fraction", cloud_cover_fraction)
    |> put_optional_number("blur_score", blur_score)
  end

  defp put_observation_success_factor_from_quality(event) do
    cond do
      is_number(ScalarValues.numeric_or_nil(event["observation_success_factor"])) ->
        event

      is_number(event["image_quality_score"]) ->
        event
        |> Map.put("observation_success_factor", event["image_quality_score"])
        |> Map.put_new("feedback_source", "branch_event.image_quality_score")

      true ->
        event
    end
  end

  defp first_numeric_field(map, fields) do
    fields
    |> Enum.map(&ScalarValues.numeric_or_nil(Map.get(map, &1)))
    |> Enum.find(&is_number/1)
  end

  defp first_encoded_field(map, fields) do
    fields
    |> Enum.map(&(map |> Map.get(&1) |> Encoding.encode_value()))
    |> Enum.find(&(is_binary(&1) and &1 != ""))
  end

  defp drop_fields(map, fields), do: Enum.reduce(fields, map, &Map.delete(&2, &1))

  defp put_optional_number(map, _field, value) when not is_number(value), do: map
  defp put_optional_number(map, field, value), do: Map.put(map, field, value)

  defp put_optional_string(map, _field, value) when value in [nil, ""], do: map
  defp put_optional_string(map, field, value), do: Map.put(map, field, value)

  defp canonical_resource_margin_field("downlink_capacity_margin"), do: "downlink_margin"
  defp canonical_resource_margin_field("battery_state_of_charge"), do: "power_margin"
  defp canonical_resource_margin_field("storage_capacity_margin"), do: "storage_margin"
  defp canonical_resource_margin_field("battery_soc"), do: "power_margin"

  defp canonical_resource_margin_field(field)
       when field in [
              "fuel_margin",
              "power_margin",
              "storage_margin",
              "downlink_margin",
              "thermal_margin_c"
            ],
       do: field

  defp canonical_resource_margin_field(_field), do: nil

  defp resource_margin_event_field(event) do
    Enum.find(
      ["fuel_margin", "power_margin", "storage_margin", "downlink_margin", "thermal_margin_c"],
      &(event |> Map.get(&1) |> ScalarValues.numeric_or_nil() |> is_number())
    )
  end

  defp normalize_resource_margin_threshold_alias(event, "downlink_margin") do
    if Map.has_key?(event, "downlink_margin_threshold") or
         not Map.has_key?(event, "downlink_capacity_margin_threshold") do
      event
    else
      event
      |> Map.put("downlink_margin_threshold", event["downlink_capacity_margin_threshold"])
      |> Map.delete("downlink_capacity_margin_threshold")
    end
  end

  defp normalize_resource_margin_threshold_alias(event, "storage_margin") do
    if Map.has_key?(event, "storage_margin_threshold") or
         not Map.has_key?(event, "storage_capacity_margin_threshold") do
      event
    else
      event
      |> Map.put("storage_margin_threshold", event["storage_capacity_margin_threshold"])
      |> Map.delete("storage_capacity_margin_threshold")
    end
  end

  defp normalize_resource_margin_threshold_alias(event, "power_margin") do
    battery_threshold =
      cond do
        Map.has_key?(event, "battery_state_of_charge_threshold") ->
          {"battery_state_of_charge_threshold", event["battery_state_of_charge_threshold"]}

        Map.has_key?(event, "battery_soc_threshold") ->
          {"battery_soc_threshold", event["battery_soc_threshold"]}

        true ->
          nil
      end

    if Map.has_key?(event, "power_margin_threshold") or is_nil(battery_threshold) do
      event
    else
      {alias_key, value} = battery_threshold

      event
      |> Map.put("power_margin_threshold", value)
      |> Map.delete(alias_key)
    end
  end

  defp normalize_resource_margin_threshold_alias(event, _field), do: event

  defp canonical_resource_availability_field("payload_available?"), do: "payload_available"
  defp canonical_resource_availability_field("antenna_available?"), do: "antenna_available"
  defp canonical_resource_availability_field("spacecraft_available?"), do: "spacecraft_available"

  defp canonical_resource_availability_field("spacecraft_availability"),
    do: "spacecraft_available"

  defp canonical_resource_availability_field(field)
       when field in ["payload_available", "antenna_available", "spacecraft_available"],
       do: field

  defp canonical_resource_availability_field(_field), do: nil

  defp resource_availability_event_field(event) do
    Enum.find(
      ["payload_available", "antenna_available", "spacecraft_available"],
      &is_boolean(event[&1])
    )
  end

  defp normalize_resource_availability_event_value(event, field) do
    case resource_availability_boolean_value(event["available"]) do
      value when is_boolean(value) ->
        Map.put(event, "available", value)

      nil ->
        case event[field] do
          value when is_boolean(value) -> Map.put(event, "available", value)
          _value -> event
        end
    end
  end

  defp resource_availability_boolean_value(value) do
    Normalization.resource_availability_boolean_value(value)
  end

  defp degraded_event_mode(event) do
    case Encoding.encode_value(Map.get(event, "mode", "degraded")) do
      value when value in [nil, ""] -> "degraded"
      value -> value
    end
  end

  defp degradation_activity_types(degradation) do
    explicit =
      Map.get(degradation, "incompatible_activity_types") ||
        Map.get(degradation, "suppressed_activity_types")

    cond do
      explicit not in [nil, []] ->
        explicit

      Map.get(degradation, "spacecraft_available") == false or
          Map.get(degradation, "spacecraft_availability") == false ->
        ["downlink", "observe", "planned_contact"]

      true ->
        ["observe"]
    end
  end
end
