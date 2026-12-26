defmodule Orbital.Timeline.Feedback.ThermalContext do
  @moduledoc false

  alias Orbital.Timeline.Feedback.{ArtifactValue, RealizedIdentity, Throughput}

  @stable_id_validation Orbital.Artifact.StableIdValidation

  @realized_fields ~w(thermal_zone_id actual_temperature_c min_operating_temperature_c
    max_operating_temperature_c thermal_margin_c thermal_status thermal_model thermal_source thermal_confidence)
  @inputs ~w(
    actual_temp_c actual_temperature_c estimated_temperature_c max_operating_temperature_c
    max_temperature_c maximum_operating_temperature_c measured_temp_c measured_temperature_c
    min_operating_temperature_c min_temperature_c minimum_operating_temperature_c planned_temp_c
    planned_temperature_c predicted_temperature_c temp_c temperature_c temperature_confidence
    temperature_delta_c temperature_margin_c temperature_model temperature_source
    temperature_status thermal_component_id thermal_confidence thermal_margin_c thermal_model
    thermal_node_id thermal_source thermal_status thermal_zone_id
  ) |> Map.from_keys(true)

  def realized(activity) do
    if Orbital.Activity.Timeline.Sparse.present?(activity, @inputs),
      do: project_realized(activity),
      else: %{}
  end

  defp project_realized(activity) do
    activity =
      activity
      |> Map.take(@realized_fields)
      |> Map.new(fn
        {key, value}
        when key in ~w(actual_temperature_c min_operating_temperature_c max_operating_temperature_c thermal_margin_c thermal_confidence) ->
          {key, Orbital.Timeline.Feedback.ExecutionUncertainty.numeric_value(value)}

        {key, value} ->
          {key, ArtifactValue.stringify_scalar(value)}
      end)

    margin =
      activity["thermal_margin_c"] ||
        derived_thermal_margin_c(
          activity["actual_temperature_c"],
          activity["min_operating_temperature_c"],
          activity["max_operating_temperature_c"]
        )

    activity
    |> ArtifactValue.maybe_put("thermal_margin_c", margin)
    |> ArtifactValue.compact_map()
  end

  def build(activity) do
    if Orbital.Activity.Timeline.Sparse.present?(activity, @inputs),
      do: project(activity),
      else: %{}
  end

  defp project(activity) do
    planned_temperature_c = planned_temperature_c(activity)
    actual_temperature_c = actual_temperature_c(activity)

    observed_temperature_c =
      actual_temperature_c || planned_temperature_c || temperature_c(activity)

    %{
      "thermal_zone_id" =>
        RealizedIdentity.first_identifier(
          activity,
          ["thermal_zone_id", "thermal_component_id", "thermal_node_id"],
          @stable_id_validation
        ),
      "temperature_c" => temperature_c(activity),
      "planned_temperature_c" => planned_temperature_c,
      "actual_temperature_c" => actual_temperature_c,
      "temperature_delta_c" => delta(actual_temperature_c, planned_temperature_c),
      "min_operating_temperature_c" => min_operating_temperature_c(activity),
      "max_operating_temperature_c" => max_operating_temperature_c(activity),
      "thermal_margin_c" => thermal_margin_c(activity, observed_temperature_c),
      "thermal_status" => first_string(activity, ["thermal_status", "temperature_status"]),
      "thermal_model" => first_string(activity, ["thermal_model", "temperature_model"]),
      "thermal_source" => first_string(activity, ["thermal_source", "temperature_source"]),
      "thermal_confidence" =>
        Throughput.first_number(activity, ["thermal_confidence", "temperature_confidence"])
    }
    |> ArtifactValue.compact_map()
  end

  defp temperature_c(activity) do
    Throughput.first_number(activity, ["temperature_c", "temp_c"])
  end

  defp planned_temperature_c(activity) do
    Throughput.first_number(activity, [
      "planned_temperature_c",
      "planned_temp_c",
      "predicted_temperature_c",
      "estimated_temperature_c"
    ])
  end

  defp actual_temperature_c(activity) do
    Throughput.first_number(activity, [
      "actual_temperature_c",
      "actual_temp_c",
      "measured_temperature_c",
      "measured_temp_c"
    ])
  end

  defp min_operating_temperature_c(activity) do
    Throughput.first_number(activity, [
      "min_operating_temperature_c",
      "minimum_operating_temperature_c",
      "min_temperature_c"
    ])
  end

  defp max_operating_temperature_c(activity) do
    Throughput.first_number(activity, [
      "max_operating_temperature_c",
      "maximum_operating_temperature_c",
      "max_temperature_c"
    ])
  end

  defp thermal_margin_c(activity, observed_temperature_c) do
    Throughput.first_number(activity, ["thermal_margin_c", "temperature_margin_c"]) ||
      derived_thermal_margin_c(
        observed_temperature_c,
        min_operating_temperature_c(activity),
        max_operating_temperature_c(activity)
      )
  end

  defp derived_thermal_margin_c(temperature_c, min_c, max_c)
       when is_number(temperature_c) and is_number(min_c) and is_number(max_c) do
    min(temperature_c - min_c, max_c - temperature_c)
  end

  defp derived_thermal_margin_c(temperature_c, nil, max_c)
       when is_number(temperature_c) and is_number(max_c),
       do: max_c - temperature_c

  defp derived_thermal_margin_c(temperature_c, min_c, nil)
       when is_number(temperature_c) and is_number(min_c),
       do: temperature_c - min_c

  defp derived_thermal_margin_c(_temperature_c, _min_c, _max_c), do: nil

  defp first_string(map, keys) do
    Enum.find_value(keys, fn key ->
      case RealizedIdentity.first_value(map, [key]) |> ArtifactValue.stringify_scalar() do
        value when value in [nil, ""] -> nil
        value -> value
      end
    end)
  end

  defp delta(actual, planned) when is_number(actual) and is_number(planned),
    do: actual - planned

  defp delta(_actual, _planned), do: nil
end
