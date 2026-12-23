defmodule Orbital.Lifetime.Decay do
  @moduledoc false
  alias Orbital.Astro.Environment.{Atmosphere, AnalyticSun, EphemerisTime, MsisAtmosphere}
  alias Orbital.Astro.ReferenceData.MsisWeather
  alias Orbital.Foundation.Epoch
  alias Orbital.Lifetime.{Orbit, Drag}
  @year 365.25 * 86400
  @sun %AnalyticSun{}
  @angle 0.36
  # The fractional day approximates the golden ratio conjugate to spread UT samples.
  @max_step 3.618 * 86400
  @loss 2.0
  def year, do: @year

  def settings,
    do: %{
      "max_angle_rad" => @angle,
      "target_loss_km" => @loss,
      "quadrature" => "eccentric_anomaly_trapezoid.v1",
      "max_step_s" => @max_step,
      "rotation_rad_s" => Drag.omega(),
      "sun_repeat_years" => 100,
      "sun_repeat_after_s" => @sun.hi - 100
    }

  def prepare(c, w) do
    epoch = Epoch.new!(c.epoch, :utc)

    opts = [
      weather: w,
      backend: c.backend,
      body_frame: {:uniform_rotation, epoch, 0, Drag.omega()}
    ]

    with :ok <- MsisWeather.validate_span(w, c.epoch, c.epoch + c.limit),
         {:ok, p} <- Atmosphere.prepare(MsisAtmosphere, opts, epoch) do
      knots =
        if w.table == :profile,
          do: for({t, _} <- Tuple.to_list(w.nodes), t > c.epoch, do: t - c.epoch),
          else: []

      Map.merge(c, %{p: p, knots: knots, slots: is_nil(w.constant) and w.table != :profile})
    else
      {:error, r} -> raise ArgumentError, "atmosphere: #{inspect(r)}"
    end
  end

  defp stage(p, t) do
    # Keep weather, calendar and Earth rotation at the true date. Only
    # the Sun direction repeats beyond the analytic ephemeris interval.
    if t > @sun.hi - 100 do
      tdb = EphemerisTime.tdb(t, :utc)
      sun = AnalyticSun.position(@sun, tdb - 100 * @year)
      {:ok, s} = Atmosphere.stage_with_sun(p, t, sun)
      s
    else
      {:ok, s} = Atmosphere.stage(p, t, nil)
      s
    end
  end

  def run(c, s, b, record \\ true) do
    samples = if record, do: [Orbit.sample(s, 0.0)], else: nil
    loop(c, s, b, 0.0, 0, 0, nil, samples, c.knots)
  end

  defp loop(c, s, b, t, k, calls, flag, samples, knots) do
    hp = Orbit.perigee(s)

    cond do
      hp <= c.floor + 1.0e-8 or t >= c.limit ->
        hit = hp <= c.floor + 1.0e-8

        rows =
          if samples do
            if hd(samples)["elapsed_s"] == t,
              do: Enum.reverse(samples),
              else: Enum.reverse([Orbit.sample(s, t) | samples])
          end

        %{hit: hit, t: t, state: s, steps: k, calls: calls, flag: flag, samples: rows}

      k >= 1_000_000 ->
        raise ArgumentError, "decay step limit exceeded"

      true ->
        now = c.epoch + t
        n = Drag.nodes(s) * c.resolution
        rates = Drag.rates(s, b, c.p.driver, stage(c.p, now), n)
        loss = -elem(rates, 0)
        per_rev = loss * Orbit.period(s.a)

        if is_map_key(c, :handoff) and per_rev > c.handoff do
          %{hit: true, t: t, state: s, steps: k, calls: calls + n, flag: nil, samples: nil}
        else
          flag = flag || if(per_rev > 1, do: Orbit.sample(s, t))
          {node, w} = secular = Orbit.secular(s)
          speed = max(abs(node - 2 * :math.pi() / @year), abs(w))
          cap = min(@max_step, @angle / speed)
          dt = min(cap, min(@loss, max(0.2, (hp - c.floor) * 0.6)) / loss) * c.step
          knots = Enum.drop_while(knots, &(&1 <= t))

          edge =
            cond do
              c.slots -> (floor(now / 10800) + 1) * 10800 - c.epoch
              knots != [] -> hd(knots)
              true -> c.limit
            end

          stop = min(min(edge, c.limit), t + dt)
          {next, stop, probes} = midpoint(c, s, b, t, stop, n, rates, secular, 0)

          samples =
            if samples && stop - hd(samples)["elapsed_s"] >= c.limit / 100,
              do: [Orbit.sample(next, stop) | samples],
              else: samples

          loop(c, next, b, stop, k + 1, calls + (1 + probes) * n, flag, samples, knots)
        end
    end
  end

  # A sharp rise in a caller profile can invalidate the initial loss
  # estimate. Retry before accepting an unresolved altitude change.
  defp midpoint(c, s, b, t, stop, n, rates, secular, retries) do
    dt = stop - t
    if dt <= 0 or retries >= 32, do: raise(ArgumentError, "unresolved decay step")
    mid = s |> add(rates, dt / 2) |> Orbit.rotate(secular, dt / 2)
    slope = Drag.rates(mid, b, c.p.driver, stage(c.p, c.epoch + t + dt / 2), n)

    if -elem(slope, 0) * dt > 2 * @loss do
      midpoint(c, s, b, t, t + dt / 2, n, rates, secular, retries + 1)
    else
      rotation = Orbit.secular(mid)
      rotation = if is_map_key(s, :u), do: {rotation, Orbit.phase_rate(mid)}, else: rotation
      next = advance(s, slope, rotation, dt)

      if Orbit.perigee(next) < c.floor do
        elapsed = crossing(s, slope, rotation, c.floor, 0.0, dt, 40)
        {advance(s, slope, rotation, elapsed), t + elapsed, retries + 1}
      else
        {next, stop, retries + 1}
      end
    end
  end

  defp crossing(_, _, _, _, _, hi, 0), do: hi

  defp crossing(s, slope, rotation, floor, lo, hi, k) do
    mid = (lo + hi) / 2

    if Orbit.perigee(advance(s, slope, rotation, mid)) > floor,
      do: crossing(s, slope, rotation, floor, mid, hi, k - 1),
      else: crossing(s, slope, rotation, floor, lo, mid, k - 1)
  end

  defp add(s, {a, x, y, i, n}, dt),
    do: %{
      a: s.a + a * dt,
      x: s.x + x * dt,
      y: s.y + y * dt,
      i: s.i + i * dt,
      node: s.node + n * dt
    }

  defp advance(%{u: u} = s, slope, {{_, _} = rotation, rate}, dt) do
    advance(Map.delete(s, :u), slope, rotation, dt) |> Map.put(:u, Orbit.wrap(u + rate * dt))
  end

  defp advance(s, slope, rotation, dt) do
    s |> Orbit.rotate(rotation, dt / 2) |> add(slope, dt) |> Orbit.rotate(rotation, dt / 2)
  end
end
