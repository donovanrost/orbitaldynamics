defmodule OrbitalWorkbench.ResultProjection do
  @moduledoc "Compact visualization data derived from actual library states and report samples."
  alias Orbital.Astro.SphericalScene

  def tracks(prepared) do
    Enum.map(prepared.assets, fn asset ->
      points =
        Enum.map(asset.trajectory.states, fn state ->
          {:ok, env} = SphericalScene.environment_at(prepared.context, state)
          position = SphericalScene.fixed(env, state.position_km)

          {latitude, lon, _height} =
            Orbital.Foundation.Ellipsoid.from_cartesian(
              Orbital.Foundation.CentralBody.surface(prepared.context.body),
              position
            )

          longitude = wrap(lon)
          {sx, sy, sz} = SphericalScene.fixed(env, env.sun_direction)

          %{
            "t" => Orbital.Foundation.Epoch.to_seconds(state.epoch),
            "lon" => longitude,
            "lat" => latitude,
            "sun_lon" => wrap(deg(:math.atan2(sy, sx))),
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
      "analyses" => Enum.map(report["analyses"], &analysis/1)
    }
  end

  # Each sample keeps which of the request model's checks it failed, as a bitmask over the
  # analysis's check list, so any model's own checks can explain an infeasible sample. Actual
  # values are kept only for near misses (a few failures), which is all the UI explains; this keeps
  # a 12-spacecraft, 36-request result to a few hundred kilobytes.
  @near_miss_failures 3
  defp analysis(a) do
    samples = a["samples"] || []
    checks = samples |> Enum.flat_map(&(&1["checks"] || [])) |> Enum.uniq_by(& &1["id"])
    index = checks |> Enum.with_index() |> Map.new(fn {c, i} -> {c["id"], i} end)

    a
    |> Map.take(
      ~w(asset_id request_id status failed_check_counts feasible_sample_count evaluated_sample_count)
    )
    |> Map.put("command", command(a["command_delivery_evidence"]))
    |> Map.put(
      "checks",
      Enum.map(
        checks,
        &%{
          "id" => &1["id"],
          "limit" => &1["limit"],
          "unit" => &1["margin_unit"],
          "comparison" => &1["margin_comparison"]
        }
      )
    )
    |> Map.put(
      "samples",
      Enum.map(samples, fn s ->
        %{
          "t" => s["epoch_s"],
          "feasible" => s["feasible"],
          "irradiance" => get_in(s, ["metrics", "nominal_irradiance_w_m2"]),
          "elevation" => get_in(s, ["metrics", "elevation_deg"]),
          "failed_mask" =>
            Enum.reduce(failed(s), 0, &Bitwise.bor(&2, Bitwise.bsl(1, index[&1["id"]]))),
          "near" =>
            if(length(failed(s)) <= @near_miss_failures,
              do: Enum.map(failed(s), &[index[&1["id"]], round_sig(&1["actual"])])
            )
        }
      end)
    )
  end

  # The uplink gate's verdict for this spacecraft and request, without the eligible-pass list.
  defp command(nil), do: nil

  defp command(e),
    do: %{
      "reason" => e["reason"],
      "ready_at_s" => e["earliest_activity_start_s"],
      "eligible_count" => length(e["eligible_contact_ids"] || [])
    }

  defp failed(sample), do: Enum.filter(sample["checks"] || [], &(&1["passed"] == false))

  defp round_sig(v) when is_float(v) and v != 0.0 do
    digits = 5 - trunc(:math.floor(:math.log10(abs(v))))
    if digits > 15, do: v, else: Float.round(v, max(digits, 0))
  end

  defp round_sig(v), do: v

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
