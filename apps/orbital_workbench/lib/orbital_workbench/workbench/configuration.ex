defmodule OrbitalWorkbench.Workbench.Configuration do
  @moduledoc "Typed form boundary for the first illumination-study adapter."

  def spacecraft(params, base) do
    config =
      base
      |> Map.put("altitude_km", number!(params, "altitude_km", 150, 2000))
      |> Map.put("local_time_ascending_node_h", number!(params, "node_hour", 0, 24))
      |> Map.put("dry_mass_kg", number!(params, "dry_mass_kg", 1, 100_000))
      |> put_in(["resource_budgets", "energy_wh"], number!(params, "energy_wh", 0, 1_000_000))
      |> put_in(
        ["payloads", "illumination", "mirror_area_m2"],
        number!(params, "mirror_area_m2", 1, 100_000)
      )
      |> put_in(
        ["payloads", "illumination", "mirror_max_dimension_m"],
        number!(params, "mirror_dimension_m", 1, 1000)
      )
      |> put_in(
        ["payloads", "illumination", "reflectivity"],
        number!(params, "reflectivity", 0.01, 1)
      )
      |> put_in(
        ["payloads", "illumination", "max_tracking_rate_deg_s"],
        number!(params, "tracking_rate", 0.001, 100)
      )

    %{name: name!(params), configuration: config}
  end

  def mission(params, craft, template) do
    count = integer!(params, "fleet_size", 1, 6)
    duration = number!(params, "duration_s", 300, 6000)
    cadence = number!(params, "sample_step_s", 5, 60)
    service_duration = number!(params, "service_duration_s", 5, 300)

    if service_duration > duration,
      do: raise(ArgumentError, "Service duration exceeds study horizon")

    assets =
      for n <- 1..count do
        craft.configuration
        |> Map.put("id", "spacecraft-#{n}")
        |> Map.put("initial_argument_of_latitude_deg", (n - 1) * 2)
      end

    request =
      hd(template["requests"])
      |> Map.put("duration_s", service_duration)
      |> Map.put("ends_at_s", template["epoch_s"] + duration)
      |> put_in(["target", "latitude_deg"], number!(params, "latitude_deg", -90, 90))
      |> put_in(["target", "longitude_deg"], number!(params, "longitude_deg", -180, 180))
      |> put_in(
        ["parameters", "minimum_irradiance_w_m2"],
        number!(params, "minimum_irradiance", 0, 1000)
      )
      |> put_in(
        ["parameters", "target_radius_km"],
        number!(params, "target_radius_km", 0.01, 100)
      )

    template
    |> Map.merge(%{
      "mission_id" => "workbench_illumination",
      "assets" => assets,
      "requests" => [request],
      "duration_s" => duration,
      "sample_step_s" => cadence,
      "max_step_s" => min(cadence, 10),
      "max_sample_gap_s" => cadence
    })
  end

  def name!(params) do
    name = params |> Map.get("name", "") |> String.trim()

    if String.length(name) not in 1..80,
      do: raise(ArgumentError, "Name must contain 1–80 characters")

    name
  end

  defp number!(params, key, low, high) do
    case Float.parse(to_string(params[key] || "")) do
      {value, ""} when value >= low and value <= high ->
        value

      _ ->
        raise ArgumentError, "#{String.replace(key, "_", " ")} must be between #{low} and #{high}"
    end
  end

  defp integer!(params, key, low, high) do
    value = number!(params, key, low, high)
    if value != trunc(value), do: raise(ArgumentError, "#{key} must be a whole number")
    trunc(value)
  end
end
