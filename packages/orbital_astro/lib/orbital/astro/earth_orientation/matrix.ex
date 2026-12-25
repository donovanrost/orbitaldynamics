defmodule Orbital.Astro.EarthOrientation.Matrix do
  @moduledoc false
  alias Orbital.Foundation.Vector3

  def transpose({{a, b, c}, {d, e, f}, {g, h, i}}), do: {{a, d, g}, {b, e, h}, {c, f, i}}
  def rotate({a, b, c}, v), do: {Vector3.dot(a, v), Vector3.dot(b, v), Vector3.dot(c, v)}

  def multiply({a, b, c}, right) do
    cols = transpose(right)
    {rotate(cols, a), rotate(cols, b), rotate(cols, c)}
  end

  # Left multiplication by a passive z rotation leaves row three untouched.
  def spin({{c, s, _}, _, _}, {{a, b, d}, {e, f, g}, last}) do
    {{c * a + s * e, c * b + s * f, c * d + s * g},
     {-s * a + c * e, -s * b + c * f, -s * d + c * g}, last}
  end

  # Passive coordinate rotations as in SOFA.
  def rx(angle) do
    c = :math.cos(angle)
    s = :math.sin(angle)
    {{1, 0, 0}, {0, c, s}, {0, -s, c}}
  end

  def ry(angle) do
    c = :math.cos(angle)
    s = :math.sin(angle)
    {{c, 0, -s}, {0, 1, 0}, {s, 0, c}}
  end

  def rz(angle) do
    c = :math.cos(angle)
    s = :math.sin(angle)
    {{c, s, 0}, {-s, c, 0}, {0, 0, 1}}
  end
end
