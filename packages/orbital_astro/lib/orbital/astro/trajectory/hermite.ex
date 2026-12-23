defmodule Orbital.Astro.Trajectory.Hermite do
  @moduledoc "Two-knot Cartesian Hermite interpolation. Velocity is the derivative of position."
  alias Orbital.Foundation.Vector3

  def sample(a, _b, dt, h, epoch) when dt == 0 and h > 0, do: %{a | epoch: epoch}
  def sample(_a, b, dt, h, epoch) when dt == h and h > 0, do: %{b | epoch: epoch}

  def sample(a, b, dt, h, epoch) when dt > 0 and dt < h do
    u = dt / h
    f = 1.0 - u
    {x, y, z} = a.position_km
    {dx, dy, dz} = Vector3.subtract(b.position_km, a.position_km)
    {vx, vy, vz} = a.velocity_km_s
    {wx, wy, wz} = b.velocity_km_s
    {px, ux} = component(x, dx, vx, wx, h, u, f)
    {py, uy} = component(y, dy, vy, wy, h, u, f)
    {pz, uz} = component(z, dz, vz, wz, h, u, f)
    %{a | position_km: {px, py, pz}, velocity_km_s: {ux, uy, uz}, epoch: epoch}
  end

  # Match orbital_trajectory::Reconstruction without fused multiply-add.
  defp component(x, d, v, w, h, u, f) do
    {x + d * u * u * (3 - 2 * u) + h * u * f * (f * v - u * w),
     d * (6 * u * f / h) + f * (1 - 3 * u) * v + u * (3 * u - 2) * w}
  end

  # Acceleration is affine. Convexity bounds its norm by the larger endpoint norm.
  def acceleration_bound(a, b, h) when h > 0 do
    delta = Vector3.subtract(b.position_km, a.position_km) |> Vector3.scale(6 / h)
    v = a.velocity_km_s
    w = b.velocity_km_s
    residual = Vector3.subtract(delta, Vector3.scale(Vector3.add(v, w), 2))

    max(
      Vector3.norm(Vector3.subtract(residual, Vector3.scale(v, 2))),
      Vector3.norm(Vector3.subtract(residual, Vector3.scale(w, 2)))
    ) / h * (1 + 1.0e-12) + 1.0e-12
  end
end
