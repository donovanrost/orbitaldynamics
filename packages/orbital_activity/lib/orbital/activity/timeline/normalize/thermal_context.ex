defmodule Orbital.Activity.Timeline.Normalize.ThermalContext do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  @inputs ~w(
    actual_temp_c actual_temperature_c estimated_temperature_c max_operating_temperature_c
    max_temperature_c maximum_operating_temperature_c measured_temp_c measured_temperature_c
    min_operating_temperature_c min_temperature_c minimum_operating_temperature_c planned_temp_c
    planned_temperature_c predicted_temperature_c temp_c temperature_c temperature_confidence
    temperature_delta_c temperature_margin_c temperature_model temperature_source
    temperature_status thermal_component_id thermal_confidence thermal_margin_c thermal_model
    thermal_node_id thermal_source thermal_status thermal_zone_id
  ) |> Map.from_keys(true)

  def build(activity, stable_id_validation) do
    if Orbital.Activity.Timeline.Sparse.present?(activity, @inputs),
      do: project(activity, stable_id_validation),
      else: %{}
  end

  defp project(activity, stable_id_validation) do
    planned_temperature_c = planned_temperature_c(activity)
    actual_temperature_c = actual_temperature_c(activity)

    observed_temperature_c =
      actual_temperature_c || planned_temperature_c || temperature_c(activity)

    %{
      "thermal_zone_id" =>
        first_stable_identifier(
          activity,
          ["thermal_zone_id", "thermal_component_id", "thermal_node_id"],
          stable_id_validation
        ),
      "temperature_c" => temperature_c(activity),
      "planned_temperature_c" => planned_temperature_c,
      "actual_temperature_c" => actual_temperature_c,
      "temperature_delta_c" => delta(actual_temperature_c, planned_temperature_c),
      "min_operating_temperature_c" => min_operating_temperature_c(activity),
      "max_operating_temperature_c" => max_operating_temperature_c(activity),
      "thermal_margin_c" => thermal_margin_c(activity, observed_temperature_c),
      "thermal_status" => first_scalar_string(activity, ["thermal_status", "temperature_status"]),
      "thermal_model" => first_scalar_string(activity, ["thermal_model", "temperature_model"]),
      "thermal_source" => first_scalar_string(activity, ["thermal_source", "temperature_source"]),
      "thermal_confidence" =>
        first_number(activity, ["thermal_confidence", "temperature_confidence"])
    }
    |> Encoding.compact_map()
  end

  defp temperature_c(activity) do
    Orbital.Activity.Timeline.Normalize.ThermalMetricPolicy.temperature_c(
      activity,
      &first_number/2
    )
  end

  defp planned_temperature_c(activity) do
    Orbital.Activity.Timeline.Normalize.ThermalMetricPolicy.planned_temperature_c(
      activity,
      &first_number/2
    )
  end

  defp actual_temperature_c(activity) do
    Orbital.Activity.Timeline.Normalize.ThermalMetricPolicy.actual_temperature_c(
      activity,
      &first_number/2
    )
  end

  defp min_operating_temperature_c(activity) do
    Orbital.Activity.Timeline.Normalize.ThermalMetricPolicy.min_operating_temperature_c(
      activity,
      &first_number/2
    )
  end

  defp max_operating_temperature_c(activity) do
    Orbital.Activity.Timeline.Normalize.ThermalMetricPolicy.max_operating_temperature_c(
      activity,
      &first_number/2
    )
  end

  defp thermal_margin_c(activity, observed_temperature_c) do
    Orbital.Activity.Timeline.Normalize.ThermalMetricPolicy.thermal_margin_c(
      activity,
      observed_temperature_c,
      &first_number/2
    )
  end

  defp first_stable_identifier(activity, keys, stable_id_validation) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_stable_identifier(
      activity,
      keys,
      &Orbital.Activity.Timeline.Rows.valid?(&1, stable_id_validation)
    )
  end

  defp first_scalar_string(activity, keys) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_scalar_string(activity, keys)
  end

  defp first_number(activity, keys) do
    Orbital.Activity.Timeline.Normalize.FieldValuePolicy.first_number(
      activity,
      keys
    )
  end

  defp delta(replacement, source) do
    Orbital.Activity.Timeline.Normalize.MetricCalculationPolicy.delta(replacement, source)
  end
end
