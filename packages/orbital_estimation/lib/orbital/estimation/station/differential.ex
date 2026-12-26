defmodule Orbital.Estimation.Station.Differential do
  @moduledoc false
  # Forward-mode derivatives in the six Cartesian coordinates. Constants stay scalar.
  def value({v, _}), do: v
  def value(v), do: v
  def row({_, g}), do: Tuple.to_list(g)
  def row(_), do: List.duplicate(0.0, 6)
  def variable(v, i), do: {v, put_elem({0, 0, 0, 0, 0, 0}, i, 1)}

  def add(a, b) when is_number(a) and is_number(b), do: a + b
  def add({a, g}, b) when is_number(b), do: {a + b, g}
  def add(a, {b, g}) when is_number(a), do: {a + b, g}
  def add({a, g}, {b, h}), do: {a + b, combine(g, 1, h, 1)}
  def sub(a, b) when is_number(a) and is_number(b), do: a - b
  def sub({a, g}, b) when is_number(b), do: {a - b, g}
  def sub(a, {b, h}) when is_number(a), do: {a - b, scale(h, -1)}
  def sub({a, g}, {b, h}), do: {a - b, combine(g, 1, h, -1)}

  def mul(a, b) when is_number(a) and is_number(b), do: a * b
  def mul({a, g}, b) when is_number(b), do: {a * b, scale(g, b)}
  def mul(a, {b, g}) when is_number(a), do: {a * b, scale(g, a)}
  def mul({a, g}, {b, h}), do: {a * b, combine(g, b, h, a)}
  def divide(a, b) when is_number(b), do: mul(a, 1 / b)
  def divide(a, {b, h}), do: mul(a, {1 / b, scale(h, -1 / (b * b))})

  def sqrt({a, g}) do
    r = :math.sqrt(a)
    {r, scale(g, 0.5 / r)}
  end

  def sqrt(a), do: :math.sqrt(a)
  def sin({a, g}), do: {:math.sin(a), scale(g, :math.cos(a))}
  def sin(a), do: :math.sin(a)
  def cos({a, g}), do: {:math.cos(a), scale(g, -:math.sin(a))}
  def cos(a), do: :math.cos(a)

  def atan2(y, x) do
    a = value(y)
    b = value(x)
    den = a * a + b * b
    add(:math.atan2(a, b), divide(sub(mul(sub(y, a), b), mul(sub(x, b), a)), den))
  end

  defp scale({a, b, c, d, e, f}, k), do: {a * k, b * k, c * k, d * k, e * k, f * k}

  defp combine({a, b, c, d, e, f}, k, {p, q, r, s, t, u}, l),
    do: {a * k + p * l, b * k + q * l, c * k + r * l, d * k + s * l, e * k + t * l, f * k + u * l}

  def dot({a, b, c}, {x, y, z}), do: add(add(mul(a, x), mul(b, y)), mul(c, z))
  def norm(v), do: sqrt(dot(v, v))
  def plus({a, b, c}, {x, y, z}), do: {add(a, x), add(b, y), add(c, z)}
  def minus({a, b, c}, {x, y, z}), do: {sub(a, x), sub(b, y), sub(c, z)}
  def times({a, b, c}, k), do: {mul(a, k), mul(b, k), mul(c, k)}

  def cross({a, b, c}, {x, y, z}),
    do: {sub(mul(b, z), mul(c, y)), sub(mul(c, x), mul(a, z)), sub(mul(a, y), mul(b, x))}
end
