defmodule Orbital.MissionVerification.PlanValidation.Network do
  @moduledoc "Independent small-network audit on the saved attitude and environmental observations."
  alias Orbital.MissionVerification.PlanValidation.{Checker, ResourceTimeline, Thermal}
  alias Orbital.Foundation.Quaternion
  alias Orbital.Foundation.Vector3, as: V
  @sigma 5.670374419e-8

  def initial(c),
    do: %{
      "temperature_k" => Map.new(c["nodes"], &{&1["id"], &1["initial_temperature_k"]}),
      "heaters" => Map.new(c["heaters"], &{&1["id"], &1["initially_on"]})
    }

  def valid?(x, c) do
    expected = initial(c)

    same_keys(x, expected) and Enum.all?(expected, fn {k, v} -> same_keys(x[k], v) end) and
      Enum.all?(x["temperature_k"], fn {_, t} -> is_number(t) and t >= 1.0e-6 and t <= 1.0e12 end) and
      Enum.all?(x["heaters"], fn {_, on} -> is_boolean(on) end)
  end

  defp same_keys(a, b), do: is_map(a) and Enum.sort(Map.keys(a)) == Enum.sort(Map.keys(b))

  def reset(c, x) do
    unless valid?(x, c), do: raise(ArgumentError, "invalid thermal network handoff")

    c
    |> update_in(["nodes"], fn ns ->
      Enum.map(ns, &Map.put(&1, "initial_temperature_k", x["temperature_k"][&1["id"]]))
    end)
    |> update_in(["heaters"], fn hs ->
      Enum.map(hs, &Map.put(&1, "initially_on", x["heaters"][&1["id"]]))
    end)
  end

  def matches?(x, y),
    do:
      is_map(x) and x["heaters"] == y["heaters"] and
        same_keys(x["temperature_k"], y["temperature_k"]) and
        Enum.all?(y["temperature_k"], fn {id, t} -> abs(x["temperature_k"][id] - t) <= 0.01 end)

  def verify(i, r, asset, m, path) do
    c = m["configuration"]
    if length(c["nodes"]) > 8 or Enum.any?(c["surfaces"], & &1["array"]), do: throw(:outside)
    models = i["study"]["resources"]["assets"][asset]

    true =
      length(c["nodes"]) in 1..8 and map_size(initial(c)["temperature_k"]) == length(c["nodes"])

    true = map_size(initial(c)["heaters"]) == length(c["heaters"])
    true = Enum.empty?(c["heaters"]) == is_nil(c["battery_resource_id"])

    for n <- c["nodes"] do
      [lo, hi] = n["survival"]
      [a, b] = n["operating"]

      true =
        is_number(n["heat_capacity_j_k"]) and n["heat_capacity_j_k"] > 0 and lo > 0 and lo <= a and
          a <= b and b <= hi
    end

    if c["heaters"] != [] do
      [battery] =
        Enum.filter(models, &(&1["model"] == "battery" and &1["id"] == c["battery_resource_id"]))

      [_] = Enum.filter(models, &(&1["configuration"]["battery_resource_id"] == battery["id"]))
    end

    timeline = ResourceTimeline.segments(i, r, asset)
    modes = i["study"]["path_constraints"]["assets"][asset]["modes"]

    [row] =
      Enum.filter(
        r["attitude_planning"]["resource_feasibility"]["assets"][asset]["models"],
        &(&1["id"] == m["id"])
      )

    true = Map.take(row["assumptions"], Map.keys(c)) == c and row["status"] == "supported"
    levels = Enum.sort_by(row["levels"], & &1["sample_step_s"], :desc)

    true =
      Enum.map(levels, & &1["sample_step_s"]) ==
        Enum.sort(i["study"]["resources"]["sample_steps_s"], :desc)

    if List.last(timeline).b - hd(timeline).a > 86400, do: throw(:outside)
    results = Enum.map(levels, &level(&1, c, timeline, modes))
    {[], List.last(results)}
  rescue
    _ ->
      {[
         Checker.issue(
           "thermal_network_history",
           path,
           "network inputs, samples, checks or final state disagree"
         )
       ], nil}
  catch
    :outside ->
      {[
         Checker.issue(
           "thermal_network_unsupported",
           path,
           "requires a resolved fixed-surface network with at most eight nodes and one day",
           "unsupported"
         )
       ], nil}
  end

  defp level(level, c, timeline, modes) do
    [first | rows] = level["samples"]
    start = hd(timeline).a
    init = initial(c)

    true =
      level["status"] == "supported" and level["uncovered_intervals"] == [] and
        first["epoch_s"] == start and first["starts_at_s"] == start and
        first["ends_at_s"] == start

    true = matches?(level["initial_state"], init) and matches?(first["state"], init)
    true = first["metrics"]["heater_load_w"] == 0 and first["state"]["heater_energy_j"] == 0

    validate_limits(
      c,
      modes[hd(timeline).mode],
      init,
      init,
      first,
      {init["temperature_k"], init["temperature_k"]}
    )

    {x, stop, joules} =
      Enum.reduce(rows, {init, start, 0.0}, fn row, {x, a, j} ->
        b = row["epoch_s"]
        dt = b - a
        mid = a + dt / 2
        seg = Enum.find(timeline, &(&1.a <= a and b <= &1.b))
        params = modes[seg.mode]

        true =
          dt > 0 and dt <= level["sample_step_s"] + 1.0e-7 and row["starts_at_s"] == a and
            row["ends_at_s"] == b and row["evaluated_at_s"] == mid

        true =
          row["phase"] == seg.phase and row["scope"] == seg.scope and
            row["mode"] == %{"name" => seg.mode, "parameters" => params}

        metrics = row["metrics"]
        env = surface_terms(c, metrics, seg, mid)
        {{y, load, heat, loss}, extrema} = trajectory(c, x, params, seg.mode, seg.phase, env, dt)
        joules = j + dt * load

        true =
          matches?(row["state"], y) and Checker.near?(metrics["heater_load_w"], load) and
            Checker.near?(row["state"]["heater_energy_j"], joules)

        true = abs(metrics["integrated_heat_input_j"] - heat) <= 1.0e-6 + abs(heat) * 1.0e-8

        true =
          abs(metrics["integrated_rejected_heat_j"] - loss) <=
            0.001 * (abs(heat) + abs(loss)) + 0.01

        true =
          abs(
            metrics["integrated_heat_input_j"] - metrics["integrated_rejected_heat_j"] -
              metrics["stored_heat_change_j"] - metrics["energy_residual_j"]
          ) < 1.0e-7

        validate_limits(c, params, x, y, row, extrema)
        {y, b, joules}
      end)

    true =
      stop == List.last(timeline).b and matches?(level["final_state"], x) and
        Checker.near?(level["final_state"]["heater_energy_j"], joules)

    final = level["final_state"]
    true = final == List.last(rows)["state"] and level["evaluated_through_s"] == stop
    true = same_keys(final["thermal_history"], x["temperature_k"])

    margins =
      for sample <- level["samples"],
          check <- sample["checks"],
          String.starts_with?(check["id"], "thermal_"),
          reduce: %{} do
        acc -> Map.update(acc, check["id"], check["margin"], &min(&1, check["margin"]))
      end

    for {id, h} <- final["thermal_history"] do
      true =
        Enum.all?(level["samples"], fn sample ->
          t = sample["state"]["temperature_k"][id]
          h["min_k"] <= t and t <= h["max_k"]
        end)

      n = Enum.find(c["nodes"], &(&1["id"] == id))
      [lo, hi] = n["survival"]
      true = Checker.near?(h["min_k"] - lo, margins["thermal_#{id}_survival_cold"])
      true = Checker.near?(hi - h["max_k"], margins["thermal_#{id}_survival_hot"])

      for {key, detail} <- h["limits"] do
        true =
          detail["method"] in ["endpoints", "resolved"] and detail["first_crossing_s"] == :null and
            detail["outside_s"] == 0

        true =
          Checker.near?(detail["margin_k"], margins[key]) and
            Checker.near?(level["minimum_margins"][key]["margin"], margins[key])
      end
    end

    true =
      map_size(margins) ==
        Enum.sum_by(final["thermal_history"], fn {_, h} -> map_size(h["limits"]) end)

    true =
      Enum.min(Map.values(margins)) ==
        Enum.min_by(final["thermal_history"][final["limiting_node"]]["limits"], fn {_, v} ->
          v["margin_k"]
        end)
        |> elem(1)
        |> Map.fetch!("margin_k")

    x
  end

  defp validate_limits(c, p, x, y, row, {low, high}) do
    for n <- c["nodes"],
        id = n["id"],
        kind <- ["survival", "operating"],
        kind == "survival" or id in p["network_operating"] do
      [lo, hi] = n[kind]

      for {side, limit, sign} <- [{"cold", lo, 1}, {"hot", hi, -1}] do
        key = "thermal_#{id}_#{kind}_#{side}"
        [check] = Enum.filter(row["checks"], &(&1["id"] == key))

        endpoint =
          min(sign * (x["temperature_k"][id] - limit), sign * (y["temperature_k"][id] - limit))

        interior = sign * (if(side == "cold", do: low[id], else: high[id]) - limit)

        true =
          check["status"] == "supported" and check["margin_unit"] == "K" and check["margin"] >= 0 and
            interior >= -0.01 and check["margin"] >= interior - 0.01 and
            check["margin"] <= endpoint + 0.01
      end
    end
  end

  defp surface_terms(%{"surfaces" => []}, _, _, _), do: %{}

  defp surface_terms(c, m, seg, mid) do
    q = Quaternion.new!(m["quaternion_wxyz"])
    pose = ResourceTimeline.pose(seg, mid)

    if pose && Quaternion.distance_deg(q, pose["quaternion_wxyz"]) > 1.0e-7,
      do: raise(ArgumentError)

    r = List.to_tuple(m["position_km"])
    nadir = V.scale(r, -1 / V.norm(r))
    cosine = max(0.0, -V.dot(nadir, List.to_tuple(m["sun_inertial"])))
    env = c["environment"]
    true = length(c["surfaces"]) == length(m["surface_loads"])

    Enum.zip(c["surfaces"], m["surface_loads"])
    |> Enum.reduce(%{}, fn {f, obs}, acc ->
      u = V.dot(Quaternion.rotate(q, List.to_tuple(f["normal_body"])), nadir)
      angle = :math.acos(max(-1.0, min(1.0, u)))
      rho = :math.asin(m["radius_km"] / V.norm(r))
      view = projected(angle, rho)
      area = f["area_m2"] * Map.get(f, "exposed_fraction", 1)

      direct =
        Thermal.solar_power(Map.put(env, "surfaces", [f]), m, q) *
          Map.get(f, "exposed_fraction", 1)

      reflected =
        area * f["absorptivity"] * env["irradiance_w_m2"] * env["albedo"] * cosine * view

      ir = area * f["emissivity"] * env["olr_w_m2"] * view
      emission = @sigma * area * f["emissivity"]
      bg = emission * (1 - view) * :math.pow(env["space_temperature_k"], 4)

      for {k, w} <-
            Enum.zip(~w(earth_view solar_w albedo_w earth_ir_w background_w), [
              view,
              direct,
              reflected,
              ir,
              bg
            ]),
          do: true = abs(obs[k] - w) < 1.0e-5

      terms = {direct + reflected + ir + bg, emission}
      Map.update(acc, f["node"], terms, fn {a, b} -> {a + elem(terms, 0), b + emission} end)
    end)
  end

  defp projected(theta, rho) do
    cond do
      theta + rho <= :math.pi() / 2 ->
        :math.cos(theta) * :math.pow(:math.sin(rho), 2)

      theta - rho >= :math.pi() / 2 ->
        0.0

      true ->
        alpha = :math.acos(min(1.0, :math.cos(rho) / :math.sin(theta)))
        beta = :math.acos(max(-1.0, min(1.0, -1 / (:math.tan(rho) * :math.tan(theta)))))

        (alpha - :math.sin(alpha) * :math.cos(rho) * :math.sin(theta) +
           beta * :math.cos(theta) * :math.pow(:math.sin(rho), 2)) / :math.pi()
    end
  end

  @doc false
  def integrate(c, x, p, name, phase, env, dt),
    do: elem(trajectory(c, x, p, name, phase, env, dt), 0)

  defp trajectory(c, x, p, name, phase, env, dt) do
    temps = x["temperature_k"]

    {latches, watts} =
      Enum.reduce(c["heaters"], {x["heaters"], %{}}, fn h, {flags, w} ->
        id = h["id"]
        n = h["node"]
        enabled = is_nil(h["enabled_modes"]) or name in h["enabled_modes"]

        on =
          if enabled,
            do: temps[n] <= h["on_k"] or (flags[id] and temps[n] < h["off_k"]),
            else: flags[id]

        q = if enabled and on, do: h["power_w"], else: 0
        {Map.put(flags, id, on), Map.update(w, n, q, &(&1 + q))}
      end)

    nodes =
      for n <- c["nodes"] do
        id = n["id"]
        {sun, rad} = Map.get(env, id, {0, 0})

        q =
          Map.get(p["network_heat_w"], id, 0) + Map.get(c["phase_heat_w"][phase], id, 0) + sun +
            Map.get(watts, id, 0)

        k = (n["sink"]["conductance_w_k"] || 0) + Map.get(p["network_rejection_w_k"], id, 0)
        {id, n["heat_capacity_j_k"], q, k, n["sink"]["temperature_k"] || 0, rad}
      end

    f = fn t ->
      losses =
        Map.new(nodes, fn {id, _, _, k, s, r} ->
          {id, k * (t[id] - s) + r * :math.pow(t[id], 4)}
        end)

      heat = Map.new(nodes, fn {id, _, q, _, _, _} -> {id, q - losses[id]} end)

      heat =
        Enum.reduce(c["couplings"], heat, fn e, acc ->
          a = e["from"]
          b = e["to"]

          v =
            e["conductance_w_k"] * (t[a] - t[b]) +
              @sigma * e["exchange_area_m2"] * (:math.pow(t[a], 4) - :math.pow(t[b], 4))

          acc |> Map.update!(a, &(&1 - v)) |> Map.update!(b, &(&1 + v))
        end)

      Map.new(nodes, fn {id, cap, _, _, _, _} -> {id, heat[id] / cap} end)
      |> Map.put(:loss, Enum.sum(Map.values(losses)))
    end

    steps = ceil(dt / 0.5)
    init = Map.put(temps, :loss, 0.0)
    {coarse, _} = rk4(f, init, steps, dt / steps)
    {fine, extrema} = rk4(f, init, 2 * steps, dt / (2 * steps))

    corrected =
      Map.merge(fine, coarse, fn k, a, b ->
        if k != :loss and abs(a - b) > 0.001, do: throw(:outside)
        a + (a - b) / 15
      end)

    {loss, state} = Map.pop!(corrected, :loss)

    {{%{"temperature_k" => state, "heaters" => latches}, Enum.sum(Map.values(watts)),
      Enum.sum_by(nodes, &elem(&1, 2)) * dt, loss}, extrema}
  end

  defp rk4(f, x, n, h) do
    Enum.reduce(1..n, {x, {x, x}}, fn _, {x, {lo, hi}} ->
      a = f.(x)
      b = f.(shift(x, a, h / 2))
      c = f.(shift(x, b, h / 2))
      d = f.(shift(x, c, h))
      next = Map.new(x, fn {k, v} -> {k, v + h * (a[k] + 2 * b[k] + 2 * c[k] + d[k]) / 6} end)

      {next,
       {Map.merge(lo, next, fn _, a, b -> min(a, b) end),
        Map.merge(hi, next, fn _, a, b -> max(a, b) end)}}
    end)
  end

  defp shift(x, d, h), do: Map.merge(x, d, fn _, a, b -> a + h * b end)
end
