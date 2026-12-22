defmodule Orbital.MissionVerification.PlanValidation.WheelBalance do
  @moduledoc """
  Independent wheel allocation from the saved inputs. Orthogonalize the three
  constraint equations directly. For minimax enumerate supporting planes and
  solve the saturated coordinates and remaining impulse in physical units.
  """
  @eps 1.0e-12
  def keys(n), do: for(i <- 1..n, do: "wheel_#{i}_momentum_nms")
  defp dot(a, b), do: Enum.sum(Enum.zip_with(a, b, &*/2))
  defp cross([a, b, c], [x, y, z]), do: [b * z - c * y, c * x - a * z, a * y - b * x]
  defp scale(v, x), do: Enum.map(v, &(&1 * x))
  defp sub(a, b), do: Enum.zip_with(a, b, &-/2)
  defp add(a, b), do: Enum.zip_with(a, b, &+/2)
  defp norm(v), do: :math.sqrt(dot(v, v))
  defp unit(v), do: scale(v, 1 / norm(v))

  defp check(false),
    do:
      throw(
        {:wheel, "wheel_configuration", "invalid wheel geometry, tensor or initial allocation"}
      )

  defp check(true), do: :ok

  def prepare(c) do
    axes = Enum.map(c["wheel_axes_body"], &unit/1)
    [a, b, d] = constraints(axes)
    g = for x <- [a, b, d], do: for(y <- [a, b, d], do: dot(x, y))
    [x, y, z] = g
    co = [cross(y, z), cross(z, x), cross(x, y)]

    check(
      dot(x, hd(co)) > 0 and
        dot(x, hd(co)) >= 1.0e-10 * norm(List.flatten(g)) * norm(List.flatten(co))
    )

    check(Map.get(c, "allocation", "pseudoinverse") in ["minimax", "pseudoinverse"])
    j = tensor!(c["inertia_tensor_kg_m2"])
    c = %{c | "wheel_axes_body" => axes, "inertia_tensor_kg_m2" => j}
    check(consistent?(c, c["initial_momentum_nms"]))
    c
  end

  def consistent?(c, h) do
    if minimax?(c) do
      expected = momentum(c, body(c, h))

      Enum.all?(Enum.zip(sub(expected, h), c["momentum_capacity_nms"]), fn {e, cap} ->
        abs(e) <= 1.0e-10 * cap
      end)
    else
      true
    end
  end

  def tensor!([[p, u, v], [r, q, w], [s, t, l]]) do
    check(Enum.all?([p, u, v, r, q, w, s, t, l], &is_number/1))
    m = max(p, max(q, l))
    check(p > 0 and max(abs(r - u), max(abs(s - v), abs(t - w))) <= @eps * m)
    [u, v, w] = [(u + r) / 2, (v + s) / 2, (w + t) / 2]
    j = [[p, u, v], [u, q, w], [v, w, l]]
    check(p * q > u * u and det(j) > 0)
    k = (p + q + l) / 2
    [a, b, d] = [k - p, k - q, k - l]

    check(
      min(a, min(b, d)) >= -@eps * m and
        min(a * b - u * u, min(a * d - v * v, b * d - w * w)) >= -@eps * m * m and
        det([[a, -u, -v], [-u, b, -w], [-v, -w, d]]) >= -@eps * m * m * m
    )

    j
  end

  def tensor!(_), do: check(false)

  defp det([x, y, z]), do: dot(x, cross(y, z))
  defp constraints(axes), do: Enum.zip_with(axes, & &1)
  def body(c, h), do: Enum.map(constraints(c["wheel_axes_body"]), &dot(&1, h))
  defp minimax?(c), do: c["allocation"] == "minimax" and length(c["wheel_axes_body"]) > 3

  def momentum(c, v) do
    h = c["initial_momentum_nms"]

    if minimax?(c),
      do: solve(c, v, [0, 0, 0]) |> elem(0),
      else: add(h, least(c, sub(v, body(c, h))))
  end

  def motor(c, h, d, side) do
    if minimax?(c),
      do: solve(c, body(c, h), scale(d, side)) |> elem(1) |> scale(side),
      else: least(c, d)
  end

  # Modified Gram-Schmidt on Aᵀ, transforming the right hand side alongside.
  defp least(c, v) do
    rows = constraints(c["wheel_axes_body"])

    basis =
      Enum.reduce(Enum.zip(rows, v), [], fn pair, basis ->
        {a, b} =
          Enum.reduce(basis, pair, fn {q, x}, {a, b} ->
            k = dot(q, a)
            {sub(a, scale(q, k)), b - k * x}
          end)

        [{unit(a), b / norm(a)} | basis]
      end)

    Enum.map(basis, fn {q, x} -> scale(q, x) end) |> Enum.zip_with(&Enum.sum/1)
  end

  defp solve(c, v, d) do
    wheels = Enum.zip(c["wheel_axes_body"], c["momentum_capacity_nms"]) |> Enum.with_index()

    normals =
      for {{a, _}, i} <- wheels,
          {{b, _}, j} <- wheels,
          i < j,
          do: cross(a, sub(b, scale(a, dot(a, b))))

    values = distribute(wheels, v, d, normals, nil)
    {h, motor} = Enum.sort(values) |> Enum.map(&elem(&1, 1)) |> Enum.unzip()
    balance!(c, h, v)
    balance!(c, motor, d)
    {h, motor}
  end

  # Compare in body coordinates. Scale by the summed wheel magnitudes so
  # cancellation between opposing rotors does not demand exact arithmetic.
  defp balance!(c, values, target) do
    scale = max(norm(target), Enum.sum_by(values, &abs/1))

    if norm(sub(body(c, values), target)) > 1.0e-10 * scale,
      do:
        throw(
          {:wheel, "wheel_allocation_balance",
           "allocated wheels do not reproduce the required body vector"}
        )
  end

  defp distribute(wheels, v, d, normals, plane) do
    candidates =
      for n <- normals, norm(n) > @eps, sign <- [1, -1] do
        n = scale(unit(n), sign)
        {free, saturated} = Enum.split_with(wheels, fn {{a, _}, _} -> abs(dot(n, a)) <= @eps end)
        span = Enum.sum(for {{a, h}, _} <- saturated, do: h * abs(dot(a, n)))
        {dot(n, v) / span, dot(n, d) / span, n, free, saturated}
      end

    peak = Enum.max(Enum.map(candidates, &elem(&1, 0)))

    {g, dg, n, free, bound} =
      candidates
      |> Enum.filter(&(peak <= @eps or elem(&1, 0) >= peak * (1 - @eps)))
      |> Enum.max_by(&elem(&1, 1))

    {fixed, r, dr} =
      Enum.reduce(bound, {[], v, d}, fn {{a, h}, i}, {fixed, r, dr} ->
        k = if dot(n, a) < 0, do: -h, else: h
        {[{i, {g * k, dg * k}} | fixed], sub(r, scale(a, g * k)), sub(dr, scale(a, dg * k))}
      end)

    rest =
      if plane == nil do
        distribute(free, r, dr, for({{a, _}, _} <- free, do: cross(a, n)), n)
      else
        sum = Enum.sum(for {{_, h}, _} <- free, do: h)
        for {{a, h}, i} <- free, do: {i, {dot(a, r) * h / sum, dot(a, dr) * h / sum}}
      end

    result = fixed ++ rest
    # A feasible point at the supporting-plane lower bound certifies optimality.
    vals = Map.new(result)

    check(
      Enum.all?(wheels, fn {{_, h}, i} ->
        abs(elem(vals[i], 0)) <= (peak + 1.0e-9 * max(1, peak)) * h
      end)
    )

    result
  end
end
