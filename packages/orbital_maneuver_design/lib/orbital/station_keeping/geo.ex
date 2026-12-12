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
        e_tolerance: Map.get(opts, :eccentricity_tolerance, 1.0e-6),
        margin: Map.get(opts, :margin_rad, 0.0),
        east: Map.get(opts, :east_west, true),
        north: Map.get(opts, :north_south, true)
      }

      if is_number(p.e_tolerance) and p.e_tolerance >= 0 and is_boolean(p.north) and
           is_boolean(p.east) and is_number(cycle) and cycle >= 4 * @day and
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
          east_west(arc, p, c, ew_due, lon, mean, future, values)

        true ->
          {:coast, values}
      end
    end
  end

  defp east_west(arc, p, c, start, lon, mean, future, values) do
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

    state = Arc.state(arc, start)
    phase0 = Arc.value(state, :longitude, c.mu)
    sun_epoch = Epoch.shift(state.epoch, p.cycle / 2)
    {:ok, {x, y, _}, _} = AnalyticSun.geometry(sun_epoch, :earth, :eci_j2000)
    radius = if p.ec == :free, do: 0.0, else: p.ec
    ex = radius * x / norm(x, y)
    ey = radius * y / norm(x, y)

    horizon = min(arc.duration - start, p.cycle)

    coast =
      for dt <- Arc.grid(horizon, @day / 16) do
        {l, _} = Arc.geographic(Arc.state(arc, start + dt), p.frame)
        {dt, Arc.wrap(l - p.slot)}
      end

    # Allow the following pair up to one revolution to reach its alignment.
    # The mean quadratic needs another half-span at its turning point.
    coast_end = min(arc.duration - start, p.cycle + @day)

    tail_peak =
      Arc.grid(coast_end - horizon, @day / 16)
      |> Enum.map(fn dt ->
        {l, _} = Arc.geographic(Arc.state(arc, start + horizon + dt), p.frame)
        abs(Arc.wrap(l - p.slot))
      end)
      |> Enum.max()

    peak = Enum.reduce(coast, tail_peak, fn {_, l}, acc -> max(abs(l), acc) end)
    reserve = abs(acceleration) * p.cycle * p.cycle / 16

    if peak + reserve <= p.box - p.margin and circle_within?(p, state.epoch, start, span, mean) do
      row =
        Map.merge(values, %{
          "opportunity" => "east_west",
          "control_epoch_s" => arc.origin + start,
          "predicted_geographic_peak_rad" => peak,
          "turning_point_reserve_rad" => reserve
        })

      # Recheck inclination no later than the end of the N-S prediction window.
      advance = min(arc.duration, p.cycle)
      {:skip, :east_west, start, advance, row}
    else
      orientations = if p.ec == :free, do: [0.0], else: [0.0, @day / 2]

      {_score, row} =
        for extra <- orientations do
          burn_delay = fn t ->
            at = min(start + t + @day / 2 + 1, arc.duration - @day)
            phase = :math.atan2(ey - mean.(:ey, at), ex - mean.(:ex, at))

            if p.ec == :free,
              do: 0.001,
              else: max(0.01, :math.fmod(phase_delay(phase0, phase), @day / 2)) + extra
          end

          t = burn_delay.(burn_delay.(0.0))
          at = min(start + t + @day / 2 + 1, arc.duration - @day)
          a_ref = mean.(:a, at)
          speed = :math.sqrt(c.mu / a_ref)

          diff =
            if p.ec == :free,
              do: 0.0,
              else:
                speed *
                  ((ex - mean.(:ex, at)) * :math.cos(phase0 + @tau * t / @day) +
                     (ey - mean.(:ey, at)) * :math.sin(phase0 + @tau * t / @day)) / 2

          # Reference the drift step to the pair midpoint. The unequal pair also
          # shifts mean longitude by -3 D P/(4 a) while the impulses are separated.
          offset = t + @day / 4 - @day / 2
          drift0 = (l2 - l0) / span - acceleration * span / 2
          drift = drift0 + acceleration * offset

          lon0 =
            l0 + drift0 * offset + acceleration * (offset * offset / 2 - @day * @day / 24) -
              3 * diff * @day / (4 * a)

          # First-order along-track displacement of a circular orbit after a
          # tangential impulse: y = dv/n * (4 sin(nt) - 3nt). Superpose both
          # impulses on the full-force coast, including the diurnal libration.
          motion = @tau / @day

          response = fn elapsed ->
            angle = motion * max(0.0, elapsed)
            (4 * :math.sin(angle) - 3 * angle) / (motion * a)
          end

          first =
            for {dt, longitude} <- coast do
              u = response.(dt - t)
              v = response.(dt - t - @day / 2)
              {longitude + diff * (u - v) / 2, (u + v) / 2}
            end

          # For a periodic quadratic the mean endpoint sits one half-span
          # off centre. Reserve that turning-point amplitude and the diurnal
          # libration at the next opportunity to avoid a one-cycle capture bias.
          goal = acceleration * span * span / 16
          amplitude = abs(goal) + 2 * radius
          endpoint = l2 - 3 * diff * @day / (4 * a) - goal
          sensitivity = -3 * (span + @day / 2 - t - @day / 4) / a
          terminal = [{endpoint + amplitude, sensitivity}, {endpoint - amplitude, sensitivity}]
          fit = terminal ++ first
          nominal = (drift + acceleration * p.cycle / 2) * a / 3

          sum =
            if p.ec == :free do
              # Reverse the secular drift toward the opposite usable edge. The
              # next opportunity may be skipped for many cycles near equilibrium.
              sign = if acceleration < 0, do: -1, else: 1
              distance = max(0.0, 0.85 * effective + sign * lon0)
              inward = -sign * :math.sqrt(2 * abs(acceleration) * distance)
              candidate = (drift - inward) * a / 3

              if longitude_peak(first, candidate) <= p.box - p.margin,
                do: candidate,
                else: minimax(fit, nominal, horizon, a)
            else
              minimax(fit, nominal, horizon, a)
            end

          peak = longitude_peak(first, sum)
          da = sum * 2 * a_ref / speed
          desired = drift - 3 * sum / a

          vertex_t =
            if abs(acceleration) > 1.0e-22,
              do: min(p.cycle, max(0, -desired / acceleration)),
              else: 0

          prediction = fn elapsed ->
            lon0 + desired * elapsed + acceleration * elapsed * elapsed / 2
          end

          {{longitude_peak(fit, sum), peak},
           %{
             "control_epoch_s" => arc.origin + start,
             "pair_delay_s" => t,
             "target_ex" => ex,
             "target_ey" => ey,
             "seed_difference_km_s" => diff,
             "seed_sum_km_s" => sum,
             "target_a_km" => a_ref + da,
             "mean_a_before_km" => a_ref,
             "eccentricity_target" => if(p.ec == :free, do: "free", else: p.ec),
             "initial_mean_longitude_rad" => lon0,
             "predicted_vertex_rad" => prediction.(vertex_t),
             "predicted_endpoint_rad" => prediction.(p.cycle),
             "predicted_geographic_peak_rad" => peak,
             "longitude_acceleration_rad_s2" => acceleration,
             "required_span_rad" => abs(acceleration) * p.cycle * p.cycle / 8,
             "cycle_infeasible" => peak + p.margin > p.box,
             "effective_half_width_rad" => effective
           }}
        end
        |> Enum.reduce(fn {{score, peak}, _} = candidate, {{best, best_peak}, _} = previous ->
          # When envelope scores agree to the eccentricity corrector tolerance,
          # prefer the smaller physical peak, then the earlier alignment.
          if score < best - 1.0e-8 or (abs(score - best) <= 1.0e-8 and peak < best_peak - 1.0e-8),
            do: candidate,
            else: previous
        end)

      {:burn, start, Map.merge(values, row)}
    end
  end

  defp circle_within?(%{ec: :free}, _, _, _, _), do: true

  defp circle_within?(p, epoch, start, span, mean) do
    Enum.all?(Arc.grid(span, @day), fn dt ->
      {:ok, {x, y, _}, _} =
        AnalyticSun.geometry(Epoch.shift(epoch, dt + @day / 2), :earth, :eci_j2000)

      mag = norm(x, y)

      norm(mean.(:ex, start + dt) - p.ec * x / mag, mean.(:ey, start + dt) - p.ec * y / mag) <=
        p.e_tolerance
    end)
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
    normal = 2 * speed * mag
    # Rotate the transverse velocity at constant energy. An uncompensated normal
    # impulse increases semimajor axis and biases the ongoing longitude cycle.
    transverse =
      -normal * normal / (speed + :math.sqrt(max(0.0, speed * speed - normal * normal)))

    burn = impulse(base, id, t, {0, transverse, normal}, c)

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
    ex = row["target_ex"]
    ey = row["target_ey"]
    sum = row["seed_sum_km_s"]
    diff = row["seed_difference_km_s"]
    t = row["pair_delay_s"]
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

  defp longitude_peak(fit, sum),
    do: Enum.reduce(fit, 0.0, fn {lon, k}, peak -> max(peak, abs(lon + k * sum)) end)

  # Each sample is affine in the pair sum. Their maximum absolute error is
  # convex. On a flat minimum prefer the nominal periodic drift correction.
  defp minimax(fit, nominal, duration, a) do
    cost = fn sum -> {longitude_peak(fit, sum), abs(sum - nominal)} end
    radius = (2 * longitude_peak(fit, nominal) + 1.0e-9) * a / duration

    {left, right} =
      Enum.reduce(1..36, {nominal - radius, nominal + radius}, fn _, {lo, hi} ->
        x = (2 * lo + hi) / 3
        y = (lo + 2 * hi) / 3
        if cost.(x) <= cost.(y), do: {lo, y}, else: {x, hi}
      end)

    (left + right) / 2
  end

  defp delay(base, phase) do
    {:ok, l} = Goal.value(base.scenario.initial_state, :longitude, base.mu)
    phase_delay(l, phase)
  end

  defp phase_delay(l, phase) do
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
