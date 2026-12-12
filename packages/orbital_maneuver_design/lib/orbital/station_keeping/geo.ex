defmodule Orbital.ManeuverDesign.StationKeeping.Geo do
  @moduledoc """
  East-west drift and eccentricity control and predictive north-south inclination control.
  At near-equatorial inclination the equinoctial f/g axes coincide with inertial
  x/y to first order. The target perigee follows the projected mid-cycle Sun.
  """
  @behaviour Orbital.ManeuverDesign.StationKeeping.Policy
  alias Orbital.Astro.Environment.AnalyticSun
  alias Orbital.Foundation.{Epoch, Vector3}
  alias Orbital.Foundation.Maneuver.ImpulsiveBurn
  alias Orbital.ManeuverDesign.{Control, Goal}
  alias Orbital.ManeuverDesign.StationKeeping.Arc
  @day 86164.0905
  @tau 2 * :math.pi()

  @impl true
  def prepare(%{longitude_rad: slot, half_width_rad: box, body_frame: frame} = opts, base)
      when is_number(slot) and is_number(box) and box > 0 do
    with {:ok, frame, _} <- Arc.prepare_frame(frame, base) do
      cycle = Map.get(opts, :cycle_s, 14 * 86400)

      p = %{
        slot: slot,
        box: box,
        lat: Map.get(opts, :latitude_half_width_rad, box),
        frame: frame,
        period: @day,
        cycle: cycle,
        ec: Map.get(opts, :eccentricity_target),
        margin: Map.get(opts, :margin_rad, 0.0),
        east: Map.get(opts, :east_west, true),
        north: Map.get(opts, :north_south, true)
      }

      if is_boolean(p.north) and is_boolean(p.east) and is_number(cycle) and cycle >= 4 * @day and
           is_number(p.lat) and p.lat > 0 and
           ((is_number(p.ec) and p.ec >= 0) or p.ec == :free) and is_number(p.margin) and
           p.margin >= 0 and
           p.margin < min(p.lat, box), do: {:ok, p}, else: {:error, :invalid_geo_box}
    end
  end

  def prepare(_, _), do: {:error, :invalid_geo_box}

  @impl true
  def quantities(p) do
    [
      {"longitude_error_rad",
       fn s ->
         {lon, _} = Arc.geographic(s, p.frame)
         Arc.wrap(lon - p.slot)
       end, {-p.box, p.box}},
      {"latitude_rad", fn s -> elem(Arc.geographic(s, p.frame), 1) end, {-p.lat, p.lat}}
    ]
  end

  def lookahead(policy, checkpoint) do
    epoch = checkpoint.state.epoch.seconds_since_j2000
    due = Map.get(checkpoint.last_actions, :east_west, epoch - policy.cycle)
    max(0, due + policy.cycle - epoch) + policy.cycle + policy.period + 1
  end

  @impl true
  def forecast(arc, p, c) do
    if arc.duration < @day do
      {:coast, %{}}
    else
      ew_due =
        case c.last_actions[:east_west] do
          nil -> 0.0
          t -> max(0, t + p.cycle - arc.origin)
        end

      dt = min(p.cycle, arc.duration - @day)
      stop = min(ew_due + p.cycle, arc.duration - @day)

      windows =
        [0.0, dt, ew_due, (ew_due + stop) / 2, stop]
        |> Enum.filter(&(&1 <= arc.duration - @day))
        |> Enum.uniq()
        |> Map.new(fn t -> {t * 1.0, Arc.window(arc, t, @day, c.samples)} end)

      samples = fn t ->
        Map.get_lazy(windows, t * 1.0, fn -> Arc.window(arc, t, @day, c.samples) end)
      end

      mean = fn q, t -> Arc.average(samples.(t), c.samples, &Arc.value(&1, q, c.mu)) end

      {initial_lon, _} = Arc.geographic(Arc.state(arc, 0), p.frame)
      reference = Arc.wrap(initial_lon - p.slot)

      lon = fn t ->
        Arc.average(samples.(t), c.samples, fn s ->
          {l, _} = Arc.geographic(s, p.frame)
          reference + Arc.wrap(l - initial_lon)
        end)
      end

      hx = mean.(:hx, 0)
      hy = mean.(:hy, 0)
      dx = mean.(:hx, dt) - hx
      dy = mean.(:hy, dt) - hy
      limit = :math.tan((p.lat - p.margin) / 2)
      n = norm(dx, dy)
      future = norm(hx + dx, hy + dy)

      values = %{
        "a_km" => mean.(:a, 0),
        "ex" => mean.(:ex, 0),
        "ey" => mean.(:ey, 0),
        "hx" => hx,
        "hy" => hy,
        "longitude_error_rad" => lon.(0)
      }

      cond do
        p.north and future >= 0.85 * limit and n > 1.0e-12 ->
          # Refine the predicted approach to the control margin on the same mean windows.
          margin = fn t -> 0.85 * limit - norm(mean.(:hx, t), mean.(:hy, t)) end
          initial = 0.85 * limit - norm(hx, hy)

          crossing =
            if initial <= 0,
              do: 0.0,
              else: Arc.root(margin, {0.0, initial}, {dt, 0.85 * limit - future})

          # Bias against the secular drift with room for daily perturbations.
          values =
            Map.merge(values, %{
              "predicted_crossing_epoch_s" => arc.origin + crossing + @day / 2,
              "target_hx" => -0.65 * limit * dx / n,
              "target_hy" => -0.65 * limit * dy / n
            })

          {:burn, 0.0, values}

        p.east and ew_due + 2 * @day < arc.duration ->
          start = ew_due
          stop = min(start + p.cycle, arc.duration - @day)
          span = stop - start
          mid = (start + stop) / 2
          {l0, l1, l2} = {lon.(start), lon.(mid), lon.(stop)}
          acceleration = 4 * (l2 - 2 * l1 + l0) / (span * span)
          a = mean.(:a, start)

          e = Enum.max(for at <- [start, mid, stop], do: norm(mean.(:ex, at), mean.(:ey, at)))

          effective =
            p.box - 2 * max(e, if(p.ec == :free, do: 0, else: p.ec)) -
              :math.pow(2 * :math.atan(future), 2) / 4 - p.margin

          target = max(-effective, min(effective, acceleration * p.cycle * p.cycle / 16))
          # Extrapolate the local quadratic through the next scheduled cycle.
          drift = (l2 - l0) / span - acceleration * span / 2
          predicted = l0 + drift * p.cycle + acceleration * p.cycle * p.cycle / 2
          da = (predicted - target) * 2 * a / (3 * (@tau / @day) * p.cycle)

          {:burn, start,
           Map.merge(values, %{
             "target_a_km" => a + da,
             "mean_a_before_km" => a,
             "ex_before" => mean.(:ex, start),
             "ey_before" => mean.(:ey, start),
             "eccentricity_target" => if(p.ec == :free, do: "free", else: p.ec),
             "longitude_acceleration_rad_s2" => acceleration,
             "required_span_rad" => abs(acceleration) * p.cycle * p.cycle / 8,
             "cycle_infeasible" =>
               effective <= 0 or abs(acceleration) * p.cycle * p.cycle / 8 > 2 * effective,
             "effective_half_width_rad" => effective
           })}

        true ->
          {:coast, values}
      end
    end
  end

  @impl true
  def design(base, p, c, id, %{"target_hx" => tx, "target_hy" => ty} = row) do
    dx = tx - row["hx"]
    dy = ty - row["hy"]
    mag = norm(dx, dy)
    a = row["a_km"]
    phase = :math.atan2(dy, dx)
    t = delay(base, phase)
    speed = :math.sqrt(c.mu / a)
    burn = impulse(base, id, t, {0, 0, 2 * speed * mag}, c)

    cs = [
      dv_control(id, :dv_3),
      %Control{
        burn_id: id,
        parameter: :epoch,
        scale: 1000,
        lower: max(0.001, t - @day / 5),
        upper: t + @day / 5,
        max_step: 3600
      }
    ]

    build(
      base,
      [burn],
      cs,
      [{:hx, tx, 1.0e-8}, {:hy, ty, 1.0e-8}],
      t + @day / 5 + 1,
      p,
      c,
      :north_south
    )
  end

  def design(base, %{ec: :free} = p, c, id, row) do
    duration = 1 + 1.5 * p.period
    base = %{base | scenario: %{base.scenario | duration_s: duration}}

    with {:ok, problem} <-
           Orbital.ManeuverDesign.Designs.maintenance_pair(
             base,
             0.001,
             p.period,
             {1 + p.period / 2, p.period, c.samples},
             row["target_a_km"],
             engine: c.engine,
             id: id
           ),
         do: {:ok, problem, duration, :east_west}
  end

  def design(base, p, c, id, row) do
    epoch = Epoch.shift(base.scenario.initial_state.epoch, p.cycle / 2)

    with {:ok, {x, y, _}, _} <- AnalyticSun.geometry(epoch, :earth, :eci_j2000) do
      mag = norm(x, y)
      {ex, ey} = {p.ec * x / mag, p.ec * y / mag}
      dx = ex - row["ex_before"]
      dy = ey - row["ey_before"]
      a = row["mean_a_before_km"]
      speed = :math.sqrt(c.mu / a)
      sum = speed * (row["target_a_km"] - a) / (2 * a)
      diff = speed * norm(dx, dy) / 2

      phase =
        if diff > 1.0e-12,
          do: :math.atan2(dy, dx),
          else: Arc.value(base.scenario.initial_state, :longitude, c.mu)

      t = delay(base, phase)
      b1 = impulse(base, id <> "-1", t, {0, (sum + diff) / 2, 0}, c)
      b2 = impulse(base, id <> "-2", t + @day / 2, {0, (sum - diff) / 2, 0}, c)
      cs = [dv_control(b1.id, :dv_2), dv_control(b2.id, :dv_2), dv_control(b1.id, :dv_1)]

      build(
        base,
        [b1, b2],
        cs,
        [{:a, row["target_a_km"], 1.0e-5}, {:ex, ex, 1.0e-8}, {:ey, ey, 1.0e-8}],
        t + @day / 2 + 1,
        p,
        c,
        :east_west
      )
    end
  end

  defp delay(base, phase) do
    {:ok, l} = Goal.value(base.scenario.initial_state, :longitude, base.mu)
    max(0.01, :math.fmod(phase - l + 2 * @tau, @tau) * @day / @tau)
  end

  defp impulse(b, id, t, dv, c),
    do:
      ImpulsiveBurn.new!(id, Epoch.shift(b.scenario.initial_state.epoch, t), dv, :rtn,
        isp_s: c.engine.isp_s
      )

  defp dv_control(id, param),
    do: %Control{
      burn_id: id,
      parameter: param,
      scale: 0.001,
      lower: -0.1,
      upper: 0.1,
      max_step: 0.01
    }

  defp build(b, burns, controls, targets, start, p, c, axis) do
    goals =
      for {q, target, tol} <- targets,
          do: %{quantity: q, target: target, tolerance: tol, window: {start, p.period, c.samples}}

    duration = start + p.period

    {:ok,
     %{
       b
       | scenario: %{b.scenario | maneuvers: burns, duration_s: duration},
         controls: controls,
         goals: goals,
         seed: axis,
         engine: c.engine
     }, duration, axis}
  end

  defp norm(x, y), do: Vector3.norm({x, y, 0})
end
