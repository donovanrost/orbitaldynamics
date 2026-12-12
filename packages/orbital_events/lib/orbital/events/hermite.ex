defmodule Orbital.Events.Hermite do
  @moduledoc false
  alias Orbital.Foundation.{StateVector, Vector3}

  def at_fraction(a, b, dt, u, epoch) do
    u2 = u * u
    u3 = u2 * u

    p =
      sum([
        {a.position_km, 2 * u3 - 3 * u2 + 1},
        {a.velocity_km_s, (u3 - 2 * u2 + u) * dt},
        {b.position_km, -2 * u3 + 3 * u2},
        {b.velocity_km_s, (u3 - u2) * dt}
      ])

    v =
      sum([
        {a.position_km, (6 * u2 - 6 * u) / dt},
        {a.velocity_km_s, 3 * u2 - 4 * u + 1},
        {b.position_km, (-6 * u2 + 6 * u) / dt},
        {b.velocity_km_s, 3 * u2 - 2 * u}
      ])

    %StateVector{position_km: p, velocity_km_s: v, epoch: epoch, frame: a.frame}
  end

  defp sum(terms),
    do:
      Enum.reduce(terms, {0.0, 0.0, 0.0}, fn {v, k}, acc ->
        Vector3.add(acc, Vector3.scale(v, k))
      end)
end
