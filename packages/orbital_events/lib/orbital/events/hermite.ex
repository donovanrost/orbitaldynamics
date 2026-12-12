defmodule Orbital.Events.Hermite do
  @moduledoc false
  alias Orbital.Foundation.StateVector

  def at_fraction(a, b, dt, u, epoch) do
    u2 = u * u
    u3 = u2 * u

    p =
      combine(a, b, 2 * u3 - 3 * u2 + 1, (u3 - 2 * u2 + u) * dt, -2 * u3 + 3 * u2, (u3 - u2) * dt)

    v =
      combine(
        a,
        b,
        (6 * u2 - 6 * u) / dt,
        3 * u2 - 4 * u + 1,
        (-6 * u2 + 6 * u) / dt,
        3 * u2 - 2 * u
      )

    %StateVector{position_km: p, velocity_km_s: v, epoch: epoch, frame: a.frame}
  end

  defp combine(a, b, h0, h1, h2, h3) do
    {px, py, pz} = a.position_km
    {vx, vy, vz} = a.velocity_km_s
    {qx, qy, qz} = b.position_km
    {wx, wy, wz} = b.velocity_km_s

    {component(px, vx, qx, wx, h0, h1, h2, h3), component(py, vy, qy, wy, h0, h1, h2, h3),
     component(pz, vz, qz, wz, h0, h1, h2, h3)}
  end

  # Retain the accumulation order (including signed zero) of the sampled ephemeris.
  defp component(p, v, q, w, h0, h1, h2, h3), do: 0.0 + p * h0 + v * h1 + q * h2 + w * h3
end
