defmodule Orbital.MissionAnalysis.Motion.Inertia do
  @moduledoc "Signed symmetric inertia matrix in body coordinates, in kg m²."
  alias Orbital.Foundation.Arguments
  alias Orbital.Foundation.Vector3, as: V

  def diagonal([x, y, z]), do: [[x, 0, 0], [0, y, 0], [0, 0, z]]

  def diagonal(_), do: raise(ArgumentError, "expected three principal moments")

  def new!({a, b, c}), do: new!([a, b, c])

  def new!([a, b, c]) do
    [{x, u, v}, {u1, y, w}, {v1, w1, z}] =
      Enum.map([a, b, c], &Arguments.vector!(&1, "inertia tensor row"))

    scale = max(x, max(y, z))

    unless scale > 0 and max(abs(u - u1), max(abs(v - v1), abs(w - w1))) <= 1.0e-12 * scale,
      do: raise(ArgumentError, "inertia tensor must be symmetric with positive diagonal")

    j =
      {{x, (u + u1) / 2, (v + v1) / 2}, {(u + u1) / 2, y, (w + w1) / 2},
       {(v + v1) / 2, (w + w1) / 2, z}}

    {{a, d, e}, {_, b, f}, {_, _, c}} = scaled(j, 1 / scale)

    unless a > 0 and a * b > d * d and det(scaled(j, 1 / scale)) > 0,
      do: raise(ArgumentError, "inertia tensor must be positive definite")

    # The second moment matrix must be positive semidefinite, including planar bodies.
    t = (a + b + c) / 2
    {p, q, r} = {t - a, t - b, t - c}

    minors = [
      p,
      q,
      r,
      p * q - d * d,
      p * r - e * e,
      q * r - f * f,
      det({{p, -d, -e}, {-d, q, -f}, {-e, -f, r}})
    ]

    unless Enum.min(minors) >= -1.0e-12,
      do: raise(ArgumentError, "inertia violates triangle inequalities")

    j
  end

  def new!(_), do: raise(ArgumentError, "expected a 3 by 3 inertia tensor")
  def list({a, b, c}), do: Enum.map([a, b, c], &Tuple.to_list/1)
  def mul({a, b, c}, v), do: {V.dot(a, v), V.dot(b, v), V.dot(c, v)}
  defp scaled({a, b, c}, k), do: {V.scale(a, k), V.scale(b, k), V.scale(c, k)}
  defp det({a, b, c}), do: V.dot(a, V.cross(b, c))
  def norm({a, b, c}), do: :math.sqrt(V.dot(a, a) + V.dot(b, b) + V.dot(c, c))

  @doc "Inverse of a symmetric positive definite 3×3 matrix, stored by rows."
  def inverse({a, b, c} = m) do
    d = det(m)
    if d <= 0, do: raise(ArgumentError, "wheel axes must have rank three")
    scaled({V.cross(b, c), V.cross(c, a), V.cross(a, b)}, 1 / d)
  end
end
