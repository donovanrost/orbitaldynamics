defmodule Orbital.Lifetime.Drag do
  @moduledoc false
  import :math
  alias Orbital.Lifetime.Orbit
  @mu Orbit.mu()
  @j2 Orbital.Foundation.CentralBody.earth().j2
  @omega 7.292115e-5
  def omega, do: @omega

  def nodes(s), do: 12 + 4 * Kernel.ceil((s.a * Orbit.eccentricity(s) - 20) / 100)

  # In the orbital plane the x axis points along the ascending node.
  # Accumulate d(energy), d(e vector) and the two plane rates, weighted
  # by dM/dE. Normal acceleration rotates the node basis as well as h.
  def rates(s, b, driver, stage, count, omega \\ @omega, j2 \\ @j2) do
    a = s.a
    e = Orbit.eccentricity(s)
    {cw, sw} = if e == 0, do: {1.0, 0.0}, else: {s.x / e, s.y / e}
    ci = cos(s.i)
    si = sin(s.i)
    cn = cos(s.node)
    sn = sin(s.node)
    beta = sqrt(1 - e * e)
    h = sqrt(@mu * a) * beta
    v = sqrt(@mu / a)
    # First-order circular J2 radial offset for the density probe. The
    # virial mean and twice-per-revolution term are derived in the guide.
    j = j2 * Orbit.radius() * Orbit.radius() / (4 * a)
    offset = 3 * j * (1 - 3 * ci * ci)
    harmonic = j * si * si
    step = 2 * pi() / count
    # Density and ballistic coefficient are SI, state is km and km/s.
    scale = -500 * b / count

    Enum.reduce(0..(count - 1), {0.0, 0.0, 0.0, 0.0, 0.0}, fn k, {da, dx, dy, di, dn} ->
      ce = cos(step * k)
      se = sin(step * k)
      weight = 1 - e * ce
      x = a * (cw * (ce - e) - sw * beta * se)
      y = a * (sw * (ce - e) + cw * beta * se)
      vx = -v * (cw * se + sw * beta * ce) / weight
      vy = v * (cw * beta * ce - sw * se) / weight
      radius = a * weight
      stretch = 1 + (offset + harmonic * (x * x - y * y) / (radius * radius)) / radius
      r = {stretch * (cn * x - sn * ci * y), stretch * (sn * x + cn * ci * y), stretch * si * y}
      rho = driver.density(stage, r)

      unless is_number(rho) and rho > 0,
        do: raise(ArgumentError, "invalid density: #{inspect(rho)}")

      ux = vx + omega * ci * y
      uy = vy - omega * ci * x
      uz = omega * si * x
      f = scale * rho * weight * sqrt(ux * ux + uy * uy + uz * uz)
      ax = f * ux
      ay = f * uy
      az = f * uz
      dh = x * ay - y * ax
      node = y * az / (h * si)

      {da + 2 * a * a * (vx * ax + vy * ay) / @mu,
       dx + (ay * h + vy * dh) / @mu + s.y * ci * node,
       dy - (ax * h + vx * dh) / @mu - s.x * ci * node, di + x * az / h, dn + node}
    end)
  end
end
