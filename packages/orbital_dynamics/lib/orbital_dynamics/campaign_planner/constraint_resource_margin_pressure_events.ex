defmodule OrbitalDynamics.CampaignPlanner.ConstraintResourceMarginPressureEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ConstraintPressureContext
  alias OrbitalDynamics.CampaignPlanner.ScalarValues

  def events(row, source_path) do
    with field when is_binary(field) <- resource_margin_field(row["metric"]),
         value when is_number(value) <- resource_margin_value(row, field) do
      [
        %{
          "type" => "resource_margin_pressure",
          "spacecraft_id" => row["spacecraft_id"] || ConstraintPressureContext.scenario_id(row),
          "scenario_id" => ConstraintPressureContext.scenario_id(row),
          "resource_field" => field,
          field => value,
          "#{field}_threshold" => ScalarValues.numeric_or_nil(row["threshold"]),
          "activity_id" => row["activity_id"],
          "source_activity_ids" => ConstraintPressureContext.source_activity_ids(row),
          "constraint_id" => row["constraint_id"],
          "constraint_metric" => row["metric"],
          "constraint_status" => row["status"],
          "violation_severity" => row["violation_severity"],
          "derivation_reasons" => [
            "constraint_report_#{row["status"]}",
            "constraint_resource_margin_pressure"
          ],
          "feedback_source" => source_path,
          "feedback_scope" => "constraint_report",
          "trust_boundary" => ConstraintPressureContext.trust_boundary(row)
        }
        |> Encoding.compact_map()
      ]
    else
      _value -> []
    end
  end

  defp resource_margin_field("projected_storage_margin"), do: "storage_margin"
  defp resource_margin_field("min_projected_storage_margin"), do: "storage_margin"
  defp resource_margin_field("storage_margin"), do: "storage_margin"
  defp resource_margin_field("projected_fuel_margin"), do: "fuel_margin"
  defp resource_margin_field("min_projected_fuel_margin"), do: "fuel_margin"
  defp resource_margin_field("fuel_margin"), do: "fuel_margin"
  defp resource_margin_field("projected_downlink_margin"), do: "downlink_margin"
  defp resource_margin_field("min_projected_downlink_margin"), do: "downlink_margin"
  defp resource_margin_field("downlink_margin"), do: "downlink_margin"
  defp resource_margin_field("projected_power_margin"), do: "power_margin"
  defp resource_margin_field("min_projected_power_margin"), do: "power_margin"
  defp resource_margin_field("power_margin"), do: "power_margin"
  defp resource_margin_field("projected_thermal_margin_c"), do: "thermal_margin_c"
  defp resource_margin_field("min_projected_thermal_margin_c"), do: "thermal_margin_c"
  defp resource_margin_field("thermal_margin_c"), do: "thermal_margin_c"
  defp resource_margin_field(_metric), do: nil

  defp resource_margin_value(row, field) do
    [
      row["value"],
      row[field],
      row["projected_#{field}"]
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end
end
