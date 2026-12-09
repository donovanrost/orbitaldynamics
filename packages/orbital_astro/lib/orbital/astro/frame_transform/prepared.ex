defmodule Orbital.Astro.FrameTransform.Prepared do
  @moduledoc """
  Passive source-to-target rotation and angular velocity (rad/s, target axes).
  Apply to positions in km and velocities in km/s at the preparation epoch.
  """
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Foundation.Vector3, as: V

  @enforce_keys [:matrix]
  defstruct @enforce_keys ++ [omega: {0, 0, 0}, tt: nil, ut1: nil]

  def position(transform, r), do: Matrix.rotate(transform.matrix, r)

  def apply(transform, r, v) do
    p = position(transform, r)
    {p, V.subtract(position(transform, v), V.cross(transform.omega, p))}
  end

  def unapply(transform, r, v) do
    back = Matrix.transpose(transform.matrix)
    inertial_velocity = V.add(v, V.cross(transform.omega, r))
    {Matrix.rotate(back, r), Matrix.rotate(back, inertial_velocity)}
  end

  def inverse(transform) do
    m = Matrix.transpose(transform.matrix)
    %{transform | matrix: m, omega: V.scale(Matrix.rotate(m, transform.omega), -1)}
  end

  def compose(next, prev) do
    %{
      next
      | matrix: Matrix.multiply(next.matrix, prev.matrix),
        omega: V.add(next.omega, position(next, prev.omega)),
        tt: next.tt || prev.tt,
        ut1: next.ut1 || prev.ut1
    }
  end
end
