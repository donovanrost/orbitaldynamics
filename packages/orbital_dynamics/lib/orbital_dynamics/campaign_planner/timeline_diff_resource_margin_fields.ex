defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffResourceMarginFields do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.OperationalFeedbackNormalization
  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.ValueEncoding

  def evidence(row) do
    [
      side_resource_margin_evidence(row, "source"),
      row,
      side_resource_margin_evidence(row, "replacement")
    ]
    |> Enum.reduce(%{}, fn evidence, merged ->
      evidence =
        evidence
        |> Encoding.stringify_keys()
        |> OperationalFeedbackNormalization.normalize_resource_margin_aliases()
        |> Encoding.compact_map()

      Map.merge(merged, evidence)
    end)
  end

  def threshold(evidence, policy, field) do
    field
    |> threshold_keys()
    |> Enum.map(
      &(ScalarValues.numeric_or_nil(evidence[&1]) ||
          ScalarValues.numeric_or_nil(policy[&1]))
    )
    |> Enum.find(&is_number/1)
  end

  def spacecraft_id(row, evidence) do
    evidence["spacecraft_id"] ||
      row["spacecraft_id"] ||
      row["scenario_id"] ||
      get_in(row, ["replacement_activity_context", "spacecraft_id"]) ||
      get_in(row, ["replacement_activity_context", "scenario_id"]) ||
      get_in(row, ["source_activity_context", "spacecraft_id"]) ||
      get_in(row, ["source_activity_context", "scenario_id"])
  end

  defp side_resource_margin_evidence(row, side) do
    context = Encoding.stringify_keys(row["#{side}_activity_context"] || %{})

    context
    |> ValueEncoding.put_default_if_present(
      "spacecraft_id",
      row["#{side}_spacecraft_id"]
    )
    |> ValueEncoding.put_default_if_present("fuel_margin", row["#{side}_fuel_margin"])
    |> ValueEncoding.put_default_if_present(
      "fuel_margin_threshold",
      row["#{side}_fuel_margin_threshold"]
    )
    |> ValueEncoding.put_default_if_present("power_margin", row["#{side}_power_margin"])
    |> ValueEncoding.put_default_if_present(
      "battery_state_of_charge",
      row["#{side}_battery_state_of_charge"]
    )
    |> ValueEncoding.put_default_if_present(
      "power_margin_threshold",
      row["#{side}_power_margin_threshold"]
    )
    |> ValueEncoding.put_default_if_present(
      "storage_margin",
      row["#{side}_storage_margin"]
    )
    |> ValueEncoding.put_default_if_present(
      "storage_margin_threshold",
      row["#{side}_storage_margin_threshold"]
    )
    |> ValueEncoding.put_default_if_present(
      "downlink_margin",
      row["#{side}_downlink_margin"]
    )
    |> ValueEncoding.put_default_if_present(
      "downlink_capacity_margin",
      row["#{side}_downlink_capacity_margin"]
    )
    |> ValueEncoding.put_default_if_present(
      "downlink_margin_threshold",
      row["#{side}_downlink_margin_threshold"]
    )
    |> ValueEncoding.put_default_if_present(
      "downlink_capacity_margin_threshold",
      row["#{side}_downlink_capacity_margin_threshold"]
    )
    |> ValueEncoding.put_default_if_present(
      "thermal_margin_c",
      row["#{side}_thermal_margin_c"]
    )
    |> ValueEncoding.put_default_if_present(
      "thermal_margin_c_threshold",
      row["#{side}_thermal_margin_c_threshold"]
    )
    |> ValueEncoding.put_default_if_present(
      "thermal_margin_threshold",
      row["#{side}_thermal_margin_threshold"]
    )
    |> ValueEncoding.put_default_if_present(
      "temperature_c",
      row["#{side}_temperature_c"]
    )
    |> ValueEncoding.put_default_if_present(
      "actual_temperature_c",
      row["#{side}_actual_temperature_c"]
    )
    |> ValueEncoding.put_default_if_present(
      "measured_temperature_c",
      row["#{side}_measured_temperature_c"]
    )
    |> ValueEncoding.put_default_if_present(
      "planned_temperature_c",
      row["#{side}_planned_temperature_c"]
    )
    |> ValueEncoding.put_default_if_present(
      "min_operating_temperature_c",
      row["#{side}_min_operating_temperature_c"]
    )
    |> ValueEncoding.put_default_if_present(
      "max_operating_temperature_c",
      row["#{side}_max_operating_temperature_c"]
    )
    |> ValueEncoding.put_default_if_present(
      "minimum_operating_temperature_c",
      row["#{side}_minimum_operating_temperature_c"]
    )
    |> ValueEncoding.put_default_if_present(
      "maximum_operating_temperature_c",
      row["#{side}_maximum_operating_temperature_c"]
    )
    |> ValueEncoding.put_default_if_present(
      "min_temperature_c",
      row["#{side}_min_temperature_c"]
    )
    |> ValueEncoding.put_default_if_present(
      "max_temperature_c",
      row["#{side}_max_temperature_c"]
    )
    |> ValueEncoding.put_default_if_present(
      "thermal_status",
      row["#{side}_thermal_status"]
    )
    |> ValueEncoding.put_default_if_present(
      "thermal_model",
      row["#{side}_thermal_model"]
    )
    |> ValueEncoding.put_default_if_present(
      "thermal_source",
      row["#{side}_thermal_source"]
    )
    |> ValueEncoding.put_default_if_present(
      "thermal_confidence",
      row["#{side}_thermal_confidence"]
    )
  end

  defp threshold_keys("thermal_margin_c"),
    do: ["thermal_margin_c_threshold", "thermal_margin_threshold"]

  defp threshold_keys(field), do: ["#{field}_threshold"]
end
