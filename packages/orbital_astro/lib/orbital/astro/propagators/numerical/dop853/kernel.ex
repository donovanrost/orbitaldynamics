defmodule Orbital.Astro.Propagators.Numerical.DOP853.Kernel do
  @moduledoc false
  alias Orbital.Astro.Propagators.Numerical.DOP853.Tableau
  alias Orbital.Foundation.Vector3

  def derivative(rhs, t, {r, v}) do
    case rhs.(t, r, v) do
      {_, _, _} = a -> {v, a}
      {:error, _} = error -> throw({:dop853_force, error})
    end
  end

  def add({x, y, z}, {a, b, c}, h), do: {x + h * a, y + h * b, z + h * c}

  def shift({r, v}, {dr, dv}, h), do: {add(r, dr, h), add(v, dv, h)}

  defp weighted(row, stages), do: {Tableau.sum(row, stages, 0), Tableau.sum(row, stages, 1)}

  defp stages(rhs, t, y, h, ks, i, last) when i <= last do
    k = derivative(rhs, t + h * Tableau.node(i), shift(y, weighted(i, ks), h))
    stages(rhs, t, y, h, Tuple.insert_at(ks, tuple_size(ks), k), i + 1, last)
  end

  defp stages(_, _, _, _, ks, _, _), do: ks

  def trial(rhs, t, y, h, first, opts) do
    ks = stages(rhs, t, y, h, {first}, 1, 11)
    next = shift(y, weighted(12, ks), h)
    scales = scales(y, next, opts)
    e5 = norm2(weighted(:err5, ks), scales)
    e3 = norm2(weighted(:err3, ks), scales)
    error = if e5 == 0, do: 0.0, else: h * e5 / :math.sqrt(6 * (e5 + 0.01 * e3))
    {next, ks, error}
  end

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
    ks = stages(rhs, t, y, h, ks, 13, 15)

    for {start, finish, group} <- [{r, nr, 0}, {v, nv, 1}] do
      delta = Vector3.subtract(finish, start)
      left = add(Vector3.scale(elem(elem(ks, 0), group), h), delta, -1)
      right = delta |> add(elem(elem(ks, 12), group), -h) |> add(left, -1)

      {start, delta, left, right, Vector3.scale(Tableau.sum(:dense0, ks, group), h),
       Vector3.scale(Tableau.sum(:dense1, ks, group), h),
       Vector3.scale(Tableau.sum(:dense2, ks, group), h),
       Vector3.scale(Tableau.sum(:dense3, ks, group), h)}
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
