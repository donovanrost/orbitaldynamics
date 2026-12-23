defmodule Orbital.Lifetime.Reentry.Terminal do
  @moduledoc false
  alias Orbital.Astro.{
    Scenario,
    EarthOrientation.Matrix,
    Environment.BodyFrame,
    Environment.NRLMSISE00
  }

  alias Orbital.Astro.ForceModels.{Force, AtmosphericDrag}
  alias Orbital.Astro.Propagators.Numerical.{DOP853, Gravity, KnownBreaks, Samples}
  alias Orbital.Foundation.{Epoch, Ellipsoid, Spacecraft, Vector3}

  def geodetic(eop, t, r) do
    case BodyFrame.at({:iers, eop, Epoch.new!(t, :utc)}, t, nil) do
      {:ok, {m, _, _, _}} -> Ellipsoid.from_cartesian(Ellipsoid.wgs84(), Matrix.rotate(m, r))
      {:error, why} -> raise ArgumentError, "Earth orientation: #{inspect(why)}"
    end
  end

  def point(eop, t, r) do
    {lat, lon, _} = geodetic(eop, t, r)
    %{"latitude_deg" => lat, "longitude_deg" => lon}
  end

  def orientation(%{cip: :exact} = timeline, first, last) do
    case Orbital.Astro.EarthOrientation.Timeline.prepare_table(
           timeline,
           Epoch.new!(first - 1, :utc),
           Epoch.new!(last + 1, :utc)
         ) do
      {:ok, table} -> table
      {:error, why} -> raise ArgumentError, "Earth orientation: #{inspect(why)}"
    end
  end

  def orientation(timeline, _, _), do: timeline

  def fly(c, state, b, duration) do
    t = Epoch.to_seconds(state.epoch)
    span = min(duration, 7 * 86400)
    limited = %{c | eop: orientation(c.eop, t, t + span)}

    case arc(limited, state, b, span) do
      {:end, last, stats} when span < duration ->
        {hit, more} = fly(c, last, b, duration - span)

        totals =
          Map.new([:accepted, :initial_rhs, :stage_rhs, :dense_rhs], fn k ->
            {k, stats[k] + more[k]}
          end)

        {hit, totals}

      {:end, _, stats} ->
        {nil, stats}

      result ->
        result
    end
  end

  defp arc(c, state, b, duration) do
    craft = Spacecraft.new!(:reentry, 1.0, area_m2: b, drag_coefficient: 1.0)
    sc = Scenario.new!(:entry, craft, state, duration_s: duration, output_step_s: duration)
    atm = {NRLMSISE00, [weather: c.weather, backend: c.backend, body_frame: {:iers, c.eop}]}
    specs = [{Gravity, [degree: 2]}, {AtmosphericDrag, [atmosphere_provider: atm]}]
    {:ok, forces} = Force.prepare_all(specs, sc, :acceleration)
    rhs = KnownBreaks.attach(Force.compile(forces), forces)
    {:ok, controller} = DOP853.prepare(max_step_s: 180)
    cursor = Samples.initial(sc, {DOP853, controller})
    loop(cursor, rhs, c, height(cursor, c))
  end

  defp height(cur, c),
    do: elem(geodetic(c.eop, cur.origin + cur.elapsed_s, cur.state.position_km), 2) - c.interface

  defp sample(cur, rhs, t) do
    case Samples.collect_times([t], cur, rhs, DOP853) do
      {:ok, _, next} -> next
      {:error, reason, _} -> raise ArgumentError, "terminal propagation: #{inspect(reason)}"
    end
  end

  defp loop(_cur, _, _, z) when z <= 0,
    do: raise(ArgumentError, "initial state at or below interface")

  defp loop(cur, _, _, _) when cur.elapsed_s >= cur.duration,
    do: {:end, cur.state, cur.controller.stats}

  defp loop(cur, rhs, c, z) do
    # Bound the search interval by the radial speed and a conservative
    # curvature allowance. Keep dense steps short during the final plunge.
    r = cur.state.position_km
    closing = max(0, -Vector3.dot(r, cur.state.velocity_km_s) / Vector3.norm(r)) + 0.03
    dt = min(180, max(0.25, z / (closing + :math.sqrt(0.006 * z))))
    cur = if z < 40, do: %{cur | proposal: min(cur.proposal || 1.0, max(1.0, dt))}, else: cur
    next = sample(cur, rhs, min(cur.duration, cur.elapsed_s + dt))
    h = height(next, c)

    if h <= 0 do
      root = bisect(cur, next, rhs, c)
      {root.state, next.controller.stats}
    else
      loop(next, rhs, c, h)
    end
  end

  defp bisect(lo, hi, _, _) when hi.elapsed_s - lo.elapsed_s <= 0.001, do: hi

  defp bisect(lo, hi, rhs, c) do
    mid = sample(lo, rhs, (lo.elapsed_s + hi.elapsed_s) / 2)
    if height(mid, c) > 0, do: bisect(mid, hi, rhs, c), else: bisect(lo, mid, rhs, c)
  end
end
