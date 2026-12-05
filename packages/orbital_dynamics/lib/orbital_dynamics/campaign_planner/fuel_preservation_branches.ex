defmodule OrbitalDynamics.CampaignPlanner.FuelPreservationBranches do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.{
    MissionStateResourceSources,
    ResourceMarginPressureEvents
  }

  def build(mission_state, policy) do
    resources =
      mission_state
      |> Map.get("resources", %{})
      |> Encoding.stringify_keys()

    fuel_sources = mission_state_resource_margin_sources(mission_state, "fuel_margin")
    fuel_source = List.first(fuel_sources)
    fuel_margin = fuel_source && fuel_source["fuel_margin"]
    requested? = truthy?(Map.get(resources, "fuel_preservation_requested"))
    low_fuel? = is_number(fuel_margin) and fuel_margin <= policy["fuel_margin_threshold"]

    objective_requested? =
      mission_state
      |> Map.get("objectives", [])
      |> Enum.any?(&(Map.get(&1, "type") == "fuel_preservation"))

    if requested? or objective_requested? or low_fuel? do
      [
        %{
          "id" => "derived_fuel_preservation",
          "label" => "Derived fuel preservation",
          "events" =>
            [%{"type" => "fuel_preservation_mode"}] ++
              resource_margin_pressure_events(
                mission_state,
                fuel_sources,
                policy,
                "fuel_margin",
                "fuel_margin_threshold",
                "fuel_margin_low"
              ),
          "metadata" => %{
            "derived_source" => mission_state_resource_source_path(mission_state, "fuel_margin")
          }
        }
      ]
    else
      []
    end
  end

  defp mission_state_resource_margin_sources(mission_state, field) do
    MissionStateResourceSources.margin_sources(
      mission_state,
      field
    )
  end

  defp mission_state_resource_source_path(mission_state, field) do
    MissionStateResourceSources.source_path(mission_state, field)
  end

  defp resource_margin_pressure_events(
         mission_state,
         sources,
         policy,
         field,
         threshold_key,
         reason
       ) do
    ResourceMarginPressureEvents.build(
      mission_state,
      sources,
      policy,
      field,
      threshold_key,
      reason
    )
  end

  defp truthy?(value), do: json_boolean_value(value) == true

  defp json_boolean_value(value) when is_boolean(value), do: value

  defp json_boolean_value(value) when is_number(value) do
    cond do
      value == 1 -> true
      value == 0 -> false
      true -> nil
    end
  end

  defp json_boolean_value(value) when is_binary(value) do
    case String.downcase(String.trim(value)) do
      "true" -> true
      "1" -> true
      "false" -> false
      "0" -> false
      _value -> nil
    end
  end

  defp json_boolean_value(_value), do: nil
end
