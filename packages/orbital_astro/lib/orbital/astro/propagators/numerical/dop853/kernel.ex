defmodule Orbital.Astro.Propagators.Numerical.DOP853.Kernel do
  @moduledoc false
  alias Orbital.Astro.Propagators.Numerical.DOP853.Tableau
  require Tableau
  alias Orbital.Foundation.Vector3

  def derivative(rhs, t, {r, v}) do
    case rhs.(t, r, v) do
      {_, _, _} = a -> {v, a}
      {:error, _} = error -> throw({:dop853_force, error})
    end
  end

  def add({x, y, z}, {a, b, c}, h), do: {x + h * a, y + h * b, z + h * c}

  def shift({r, v}, {dr, dv}, h), do: {add(r, dr, h), add(v, dv, h)}

  def trial(rhs, t, y, h, first, opts), do: Tableau.trial(rhs, t, y, h, first, opts)

  def scales({r, v}, {r1, v1}, opts),
    do:
      {scale(r, r1, opts.abs_position_km, opts.rel),
       scale(v, v1, opts.abs_velocity_km_s, opts.rel)}

  defp scale({x, y, z}, {a, b, c}, atol, rel),
    do:
      {atol + rel * max(abs(x), abs(a)), atol + rel * max(abs(y), abs(b)),
       atol + rel * max(abs(z), abs(c))}

  def norm2({r, v}, {sr, sv}), do: square(r, sr) + square(v, sv)
  defp square({x, y, z}, {a, b, c}), do: x / a * (x / a) + y / b * (y / b) + z / c * (z / c)

  def dense(rhs, t, {r, v} = y, h, {nr, nv}, ks) do
    dense = Tableau.dense(rhs, t, y, h, ks)

    for {start, finish, group} <- [{r, nr, 0}, {v, nv, 1}] do
      delta = Vector3.subtract(finish, start)
      left = add(Vector3.scale(elem(elem(ks, 0), group), h), delta, -1)
      right = delta |> add(elem(elem(ks, 12), group), -h) |> add(left, -1)

      {d0, d1, d2, d3} = elem(dense, group)

      {start, delta, left, right, Vector3.scale(d0, h), Vector3.scale(d1, h),
       Vector3.scale(d2, h), Vector3.scale(d3, h)}
    end
    |> List.to_tuple()
  end

  def evaluate({r, v}, u), do: {evaluate_vector(r, u), evaluate_vector(v, u)}

  defp evaluate_vector({y, a, b, c, d, e, f, g}, u) do
    w = 1 - u
    p = add(f, g, u)
    p = add(e, p, w)
    p = add(d, p, u)
    p = add(c, p, w)
    p = add(b, p, u)
    p = add(a, p, w)
    add(y, p, u)
  end
end
