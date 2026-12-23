defmodule Orbital.Deployment.Orbit do
  @moduledoc false
  alias Orbital.Astro.{Constellation.ShellOrbit, LocalOrbitalFrame, OrbitDesign, Propagators.J2}
  alias Orbital.Foundation.{CentralBody, Frame, StateVector, Vector3, OrbitElements, Arguments}
  @earth CentralBody.earth()
  @r @earth.equatorial_radius_km
  @mu @earth.mu_km3_s2
  @deg 180 / :math.pi()
  @year 365.2422 * 86400
  def year, do: @year
  def radius, do: @r
  def mu, do: @mu
  def wrap(x), do: OrbitDesign.wrap_deg(x + 180) - 180
  def kepler(a), do: @deg * :math.sqrt(@mu / (a * a * a))

  def model({_, data}, j2) do
    a = data["mean_radius_km"]
    n = kepler(a)

    %{
      a: a,
      i: data["mean_inclination_deg"],
      n: n,
      j2: j2,
      u: if(j2, do: 360 / data["period_s"], else: n),
      w: if(j2, do: data["node_rate_deg_s"], else: 0.0)
    }
  end

  # Calibrate both secular J2 coefficients in the generator's mean-radius convention.
  def rates(m, a) do
    x = m.a / a
    k = x * :math.sqrt(x)
    {k * (m.n + (m.u - m.n) * x * x), m.w * k * x * x}
  end

  def position(a, i, w, u) do
    c = :math.cos(w / @deg)
    s = :math.sin(w / @deg)
    x = a * :math.cos(u / @deg)
    z = a * :math.sin(u / @deg)
    y = z * :math.cos(i / @deg)
    {c * x - s * y, s * x + c * y, z * :math.sin(i / @deg)}
  end

  def state(r, v, epoch), do: StateVector.new!(r, v, epoch, Frame.earth_inertial_j2000())

  def release(%{j2: false} = m, a, u, w, epoch, _) do
    state(position(a, m.i, w, u), position(:math.sqrt(@mu / a), m.i, w, u + 90), epoch)
  end

  def release(_m, _a, u, w, epoch, orbit) do
    row = ShellOrbit.member(orbit, w, OrbitDesign.wrap_deg(u))
    state(List.to_tuple(row["position_km"]), List.to_tuple(row["velocity_km_s"]), epoch)
  end

  def separate(m, initial, dt, dv, last) do
    check!(initial, m)
    chief = coast(initial, dt, m)
    {:ok, frame} = LocalOrbitalFrame.prepare(chief, :rtn, :inertial)

    {_, v} =
      LocalOrbitalFrame.from_local(
        frame,
        {0, 0, 0},
        Vector3.scale(Arguments.vector!(dv, "rtn_m_s"), 0.001)
      )

    actual = coast(%{chief | velocity_km_s: Vector3.add(chief.velocity_km_s, v)}, last - dt, m)
    check!(actual, m)
    mean = estimate(actual, m)
    if abs(mean.i - m.i) > 0.05, do: raise(ArgumentError, "incompatible mean inclination")
    Map.put(mean, :state, actual)
  end

  defp check!(state, m) do
    el = OrbitElements.from_state!(state, @earth)

    if el.eccentricity > 0.01 or abs(el.inclination_deg - m.i) > 0.2 or
         (el.semi_major_axis_km < @r + 150 or el.semi_major_axis_km > @r + 2100),
       do: raise(ArgumentError, "expected near-circular LEO at target inclination")
  end

  defp coast(s, dt, _) when dt == 0, do: s

  defp coast(s, dt, m) do
    body = if m.j2, do: @earth, else: %{@earth | j2: 0.0}
    {:ok, b} = J2.coast(s, body, dt, 10.0)
    b
  end

  # Fit one complete ascending-to-ascending orbit. Extrapolate its node back
  # to the state epoch rather than using the instantaneous osculating node.
  def estimate(s, m) do
    {first, dt, _, _} = cross(s, m, 0.0, 0.0, 0.0)
    {last, t, r, i} = cross(first, m, 0.0, 0.0, 0.0)
    rate = wrap(longitude(last) - longitude(first)) / t

    %{
      a: r / t,
      i: i / t,
      u: OrbitDesign.wrap_deg(-360 * dt / t),
      w: OrbitDesign.wrap_deg(longitude(first) - rate * dt)
    }
  end

  defp longitude(%{position_km: {x, y, _}}), do: @deg * :math.atan2(y, x)

  defp inclination(s) do
    {x, y, z} = Vector3.cross(s.position_km, s.velocity_km_s)
    @deg * :math.atan2(:math.sqrt(x * x + y * y), z)
  end

  defp cross(_, _, t, _, _) when t > 12000, do: raise(ArgumentError, "no ascending node")

  defp cross(s, m, t, r, i) do
    b = coast(s, 20.0, m)
    hit = elem(s.position_km, 2) < 0 and elem(b.position_km, 2) >= 0
    dt = if hit, do: refine(s, m, 0.0, 20.0, 31), else: 20.0
    b = if hit, do: coast(s, dt, m), else: b
    r = r + dt * (Vector3.norm(s.position_km) + Vector3.norm(b.position_km)) / 2
    i = i + dt * (inclination(s) + inclination(b)) / 2
    if hit, do: {b, t + dt, r, i}, else: cross(b, m, t + dt, r, i)
  end

  defp refine(_, _, _, hi, 0), do: hi

  defp refine(s, m, lo, hi, k) do
    mid = (lo + hi) / 2

    if elem(coast(s, mid, m).position_km, 2) < 0,
      do: refine(s, m, mid, hi, k - 1),
      else: refine(s, m, lo, mid, k - 1)
  end
end
