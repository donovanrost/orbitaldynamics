defmodule Orbital.Astro.FrameTransform.Prepared do
  @moduledoc """
  Passive kinematic transform at one epoch. The optional offset is the source
  origin's position and coordinate velocity in target axes (km, km/s).
  Angular velocity is in target axes (rad/s).
  """
  alias Orbital.Astro.EarthOrientation.Matrix
  alias Orbital.Foundation.Vector3, as: V
  import Kernel, except: [apply: 3]
  @enforce_keys [:matrix]
  defstruct @enforce_keys ++ [omega: {0, 0, 0}, tt: nil, ut1: nil, offset: nil]

  def position(%{offset: nil} = t, r), do: Matrix.rotate(t.matrix, r)
  def position(%{offset: {p, _}} = t, r), do: V.add(Matrix.rotate(t.matrix, r), p)

  def apply(%{offset: nil} = t, r, v), do: rotate(t, r, v)

  def apply(%{offset: {p, u}} = t, r, v) do
    {x, y} = rotate(t, r, v)
    {V.add(x, p), V.add(y, u)}
  end

  def rotate(t, r, v) do
    p = Matrix.rotate(t.matrix, r)
    {p, V.subtract(Matrix.rotate(t.matrix, v), V.cross(t.omega, p))}
  end

  def unapply(%{offset: {p, u}} = t, r, v), do: back(t, V.subtract(r, p), V.subtract(v, u))
  def unapply(t, r, v), do: back(t, r, v)

  defp back(t, r, v) do
    m = Matrix.transpose(t.matrix)
    {Matrix.rotate(m, r), Matrix.rotate(m, V.add(v, V.cross(t.omega, r)))}
  end

  def inverse(t) do
    m = Matrix.transpose(t.matrix)

    offset =
      case Map.get(t, :offset) do
        nil -> nil
        {p, u} -> back(t, V.scale(p, -1), V.scale(u, -1))
      end

    back = %{t | matrix: m, omega: V.scale(Matrix.rotate(m, t.omega), -1)}
    if offset, do: %{back | offset: offset}, else: back
  end

  def compose(next, prev) do
    offset =
      case prev.offset do
        nil -> next.offset
        {p, u} -> apply(next, p, u)
      end

    %{
      next
      | matrix: Matrix.multiply(next.matrix, prev.matrix),
        omega: V.add(next.omega, Matrix.rotate(next.matrix, prev.omega)),
        offset: offset,
        tt: next.tt || prev.tt,
        ut1: next.ut1 || prev.ut1
    }
  end
end
