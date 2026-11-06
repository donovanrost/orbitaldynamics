defmodule OrbitalWorkbench.ResultProjection do
  @moduledoc "Compact visualization data derived from actual library states and report samples."
  alias OrbitalDynamics.MissionAnalysis.SphericalScene

  def tracks(prepared) do
    Enum.map(prepared.assets, fn asset ->
      points =
        Enum.map(asset.trajectory.states, fn state ->
          {:ok, env} = SphericalScene.environment_at(prepared.context, state)
          {x, y, z} = state.position_km
          longitude = wrap(deg(:math.atan2(y, x) - env.rotation_angle_rad))
          latitude = deg(:math.atan2(z, :math.sqrt(x * x + y * y)))
          {sx, sy, sz} = env.sun_direction

          %{
            "t" => state.epoch.seconds_since_j2000,
            "lon" => longitude,
            "lat" => latitude,
            "sun_lon" => wrap(deg(:math.atan2(sy, sx) - env.rotation_angle_rad)),
            "sun_lat" => deg(:math.asin(sz))
          }
        end)

      %{"id" => asset.id, "points" => points}
    end)
  end

  def stage(report, name) do
    %{
      "name" => name,
      "activities" => report["activities"],
      "requests" => report["requests"],
      "opportunities" => report["opportunities"],
      "budgets" => report["remaining_resource_budgets"],
      "limits" => report["model_limits"],
      "resources" => resources(report),
      "planning_status" => get_in(report, ["attitude_planning", "planning_status"]),
      "analyses" =>
        Enum.map(report["analyses"], fn a ->
          Map.take(
            a,
            ~w(asset_id request_id status failed_check_counts feasible_sample_count evaluated_sample_count)
          )
          |> Map.put(
            "samples",
            Enum.map(a["samples"] || [], fn s ->
              %{
                "t" => s["epoch_s"],
                "feasible" => s["feasible"],
                "irradiance" => get_in(s, ["metrics", "nominal_irradiance_w_m2"]),
                "elevation" => get_in(s, ["metrics", "elevation_deg"])
              }
            end)
          )
        end)
    }
  end

  defp resources(report) do
    assets = get_in(report, ["attitude_planning", "resource_feasibility", "assets"]) || %{}

    for {asset, data} <- assets, model <- data["models"], model["id"] == "battery" do
      level = Enum.min_by(model["levels"], & &1["sample_step_s"])

      %{
        "asset_id" => asset,
        "reserve_wh" => model["assumptions"]["reserve_wh"],
        "points" =>
          Enum.map(
            level["samples"],
            &%{"t" => &1["epoch_s"], "value" => &1["state"]["energy_wh"]}
          )
      }
    end
  end

  defp deg(radians), do: radians * 180 / :math.pi()
  defp wrap(degrees), do: degrees - 360 * :math.floor((degrees + 180) / 360)
end
