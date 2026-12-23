defmodule Orbital.Lifetime.Reentry.Footprint do
  @moduledoc false
  alias Orbital.Foundation.{Epoch, Vector3}
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Lifetime.{Orbit, Reentry.Terminal}
  import :math

  def build(nil, _, _, _), do: nil
  def build(_, _, %{"censored" => n}, _) when n > 0, do: nil

  def build(state, heuristic, sampled, eop) do
    {basis, lo, hi, draws} =
      if sampled do
        p = sampled["percentiles"]
        {"sampled", p["p05"]["epoch_s"], p["p95"]["epoch_s"], sampled["draws"]}
      else
        {"heuristic", heuristic["lower_epoch_s"], heuristic["upper_epoch_s"], []}
      end

    plane = plane(state)
    bound = Enum.reduce(draws, plane.latitude, fn d, x -> max(x, d["plane_latitude_deg"]) end)
    # Allow for geocentric to geodetic latitude and the pole tilt from J2000 through 2100.
    bound = min(90.0, bound + 1.0)

    track =
      if hi - lo <= 86400 do
        timeline = Terminal.orientation(eop, lo, hi)
        count = max(1, Kernel.ceil((hi - lo) / 30))
        times = for k <- 0..count, do: if(k == count, do: hi, else: lo + (hi - lo) * k / count)
        times = if plane.t >= lo and plane.t <= hi, do: [plane.t | times], else: times

        for t <- Enum.sort(Enum.uniq(times)) do
          Map.put(Terminal.point(timeline, t, position(plane, t)), "epoch_s", t)
        end
      end

    %{
      "basis" => basis,
      "coverage" => if(track, do: "track", else: "envelope"),
      "track" => track,
      "latitude_envelope" => %{"min_deg" => -bound, "max_deg" => bound}
    }
  end

  def plane(state) do
    r = state.position_km
    a = Vector3.norm(r)
    h = Vector3.cross(r, state.velocity_km_s)
    normal = Vector3.scale(h, 1 / Vector3.norm(h))
    i = acos(max(-1, min(1, elem(normal, 2))))
    {rate, _} = Orbit.secular(%{a: a, x: 0, y: 0, i: i})

    %{
      r: r,
      transverse: Vector3.cross(normal, r),
      t: Epoch.to_seconds(state.epoch),
      n: 2 * pi() / Orbit.period(a),
      rate: rate,
      latitude: min(i, pi() - i) * 180 / pi()
    }
  end

  def position(p, t) do
    dt = t - p.t
    v = Vector3.add(Vector3.scale(p.r, cos(p.n * dt)), Vector3.scale(p.transverse, sin(p.n * dt)))
    Matrix.rotate(Matrix.rz(-p.rate * dt), v)
  end
end
