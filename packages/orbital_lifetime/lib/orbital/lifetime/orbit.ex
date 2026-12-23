defmodule Orbital.Lifetime.Orbit do
  @moduledoc false
  alias Orbital.Foundation.{CentralBody, OrbitElements, StateVector, Frame, Arguments, Vector3}
  alias Orbital.Astro.Propagators.J2
  import :math
  @earth CentralBody.earth()
  @mu @earth.mu_km3_s2
  @radius @earth.equatorial_radius_km
  @rad :math.pi() / 180

  def radius, do: @radius
  def mu, do: @mu
  def eccentricity(s), do: sqrt(s.x * s.x + s.y * s.y)
  def perigee(s), do: s.a * (1 - eccentricity(s)) - @radius
  def apogee(s), do: s.a * (1 + eccentricity(s)) - @radius
  def period(a), do: 2 * pi() * sqrt(a * a * a / @mu)

  def initial(%{"position_km" => r, "velocity_km_s" => v} = input, epoch)
      when map_size(input) == 2 and is_list(r) and is_list(v) do
    StateVector.new!(
      Arguments.vector!(r, "position_km"),
      Arguments.vector!(v, "velocity_km_s"),
      epoch,
      Frame.earth_inertial_j2000()
    )
    |> mean()
  end

  def initial(
        %{
          "perigee_km" => p,
          "apogee_km" => q,
          "inclination_deg" => i,
          "raan_deg" => n,
          "argument_of_perigee_deg" => w
        } = input,
        _
      )
      when map_size(input) == 5 do
    unless Enum.all?([p, q, i, n, w], &Arguments.finite_number?/1) and p >= 0 and p <= q and
             q <= 2000 and i >= 0.1 and i <= 179.9,
           do: raise(ArgumentError, "invalid mean LEO elements")

    a = @radius + (p + q) / 2
    e = (q - p) / (2 * a)
    %{a: a, x: e * cos(w * @rad), y: e * sin(w * @rad), i: i * @rad, node: n * @rad}
  end

  def initial(_, _), do: raise(ArgumentError, "expected Cartesian state or mean elements")

  # Reversing the velocity reverses a gravity-only trajectory. Use midpoint
  # samples on either side of the epoch so secular drift cancels to first order.
  def mean(state) do
    el = OrbitElements.from_state!(state, @earth)

    unless el.orbit_class == :elliptic and el.perigee_radius_km > @radius and
             el.apogee_radius_km < @radius + 2100 and is_number(el.raan_deg),
           do: raise(ArgumentError, "expected inclined Earth orbit in LEO")

    node = el.raan_deg * @rad
    dt = period(el.semi_major_axis_km) / 128
    zero = %{a: 0.0, x: 0.0, y: 0.0, i: 0.0, node: 0.0}

    Enum.reduce([1, -1], zero, fn sign, acc ->
      start = reverse(state, sign)

      {_, sum} =
        Enum.reduce(1..64, {start, acc}, fn k, {s, m} ->
          {:ok, b} = J2.coast(s, @earth, if(k == 1, do: dt / 2, else: dt), 12.0)
          o = OrbitElements.from_state!(reverse(b, sign), @earth)
          w = (o.argument_of_periapsis_deg || 0) * @rad
          d = o.raan_deg * @rad - node

          {b,
           %{
             a: m.a + o.semi_major_axis_km / 128,
             x: m.x + o.eccentricity * cos(w) / 128,
             y: m.y + o.eccentricity * sin(w) / 128,
             i: m.i + o.inclination_deg * @rad / 128,
             node: m.node + (node + atan2(sin(d), cos(d))) / 128
           }}
        end)

      sum
    end)
  end

  defp reverse(s, 1), do: s
  defp reverse(s, -1), do: %{s | velocity_km_s: Vector3.scale(s.velocity_km_s, -1)}

  def secular(s) do
    p = s.a * (1 - s.x * s.x - s.y * s.y)
    c = cos(s.i)
    f = 1.5 * @earth.j2 * sqrt(@mu / (s.a * s.a * s.a)) * @radius * @radius / (p * p)
    {-f * c, f * (5 * c * c - 1) / 2}
  end

  def rotate(s, {n, w}, dt) do
    c = cos(w * dt)
    u = sin(w * dt)
    %{s | node: s.node + n * dt, x: c * s.x - u * s.y, y: u * s.x + c * s.y}
  end

  def sample(s, t) do
    %{
      "elapsed_s" => t,
      "semi_major_axis_km" => s.a,
      "eccentricity" => eccentricity(s),
      "ex" => s.x,
      "ey" => s.y,
      "perigee_km" => perigee(s),
      "apogee_km" => apogee(s),
      "inclination_deg" => s.i / @rad,
      "raan_deg" => s.node / @rad
    }
  end
end
