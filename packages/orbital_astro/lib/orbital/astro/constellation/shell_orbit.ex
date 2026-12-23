defmodule Orbital.Astro.Constellation.ShellOrbit do
  @moduledoc false
  alias Orbital.Astro.{OrbitDesign, Propagators.J2}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, OrbitElements, StateVector, Vector3}
  @step 10
  @deg 180 / :math.pi()

  def calibrate!(altitude, target, year) do
    body = CentralBody.earth()
    radius = body.equatorial_radius_km + altitude

    inclination =
      if target == :sso,
        do: OrbitDesign.sun_synchronous_inclination_deg!(body, altitude, year),
        else: target

    calibrate(radius, inclination, radius, target, year, body, 1)
  end

  defp calibrate(r, i, radius, target, year, body, iteration) do
    rad = i / @deg
    speed = :math.sqrt(body.mu_km3_s2 / r)

    seed =
      StateVector.new!(
        {r, 0.0, 0.0},
        {0.0, speed * :math.cos(rad), speed * :math.sin(rad)},
        Epoch.new!(0, :utc),
        Frame.earth_inertial_j2000()
      )

    # The calibration mesh is already in elapsed seconds. Reconstructing its
    # quadrature weights from absolute epochs makes the seed depend on clock rounding.
    {grid, period, last} = orbit(seed, body, [{0.0, seed}], 0)
    {x, y, _} = last.position_km
    rate = :math.atan2(y, x) * @deg / period

    {mean_r, mean_i} =
      [{period, last} | grid]
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.reduce({0.0, 0.0}, fn [{tb, b}, {ta, a}], {ar, ai} ->
        w = (tb - ta) / (2 * period)

        {ar + w * (Vector3.norm(a.position_km) + Vector3.norm(b.position_km)),
         ai + w * (inclination(a) + inclination(b))}
      end)

    dr = radius - mean_r

    di =
      if target == :sso,
        do: (360 / year - rate) / (-rate * :math.tan(rad) / @deg),
        else: target - mean_i

    converged = if target == :sso, do: abs(rate * year / 360 - 1) < 1.0e-7, else: abs(di) < 1.0e-7

    cond do
      abs(dr) < 0.0001 and converged ->
        data = %{
          "seed_radius_km" => r,
          "seed_osculating_eccentricity" => OrbitElements.from_state!(seed, body).eccentricity,
          "seed_inclination_deg" => i,
          "mean_radius_km" => mean_r,
          "mean_inclination_deg" => mean_i,
          "period_s" => period,
          "node_rate_deg_s" => rate,
          "iterations" => iteration
        }

        {List.to_tuple(Enum.reverse(Enum.map(grid, &elem(&1, 1)))), data}

      iteration >= 12 ->
        raise ArgumentError, "J2 shell calibration did not converge"

      true ->
        calibrate(r + dr, i + di, radius, target, year, body, iteration + 1)
    end
  end

  defp orbit(a, body, grid, n) when n < 2000 do
    b = coast(a, body, @step)

    if elem(a.position_km, 2) < 0 and elem(b.position_km, 2) >= 0 do
      dt = node(a, body, 0.0, @step, 32)
      {grid, n * @step + dt, coast(a, body, dt)}
    else
      orbit(b, body, [{(n + 1) * @step, b} | grid], n + 1)
    end
  end

  defp node(_a, _body, lo, hi, 0), do: (lo + hi) / 2

  defp node(a, body, lo, hi, n) do
    mid = (lo + hi) / 2

    if elem(coast(a, body, mid).position_km, 2) > 0,
      do: node(a, body, lo, mid, n - 1),
      else: node(a, body, mid, hi, n - 1)
  end

  defp coast(state, body, dt) do
    {:ok, next} = J2.coast(state, body, dt, @step)
    next
  end

  def offset(data, node_deg, phase_deg) do
    dt = data["period_s"] * phase_deg / 360
    {dt, (node_deg - data["node_rate_deg_s"] * dt) / @deg}
  end

  def member({grid, data}, node_deg, phase_deg) do
    {dt, angle} = offset(data, node_deg, phase_deg)
    index = min(floor(dt / @step), tuple_size(grid) - 1)
    state = coast(elem(grid, index), CentralBody.earth(), dt - index * @step)

    rotate = fn {x, y, z} ->
      [
        x * :math.cos(angle) - y * :math.sin(angle),
        x * :math.sin(angle) + y * :math.cos(angle),
        z
      ]
    end

    %{
      "position_km" => rotate.(state.position_km),
      "velocity_km_s" => rotate.(state.velocity_km_s)
    }
  end

  defp inclination(state) do
    {x, y, z} = Vector3.cross(state.position_km, state.velocity_km_s)
    :math.atan2(:math.sqrt(x * x + y * y), z) * @deg
  end
end
