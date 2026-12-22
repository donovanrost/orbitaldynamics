defmodule Orbital.MissionAnalysis.Motion.Allocation do
  @moduledoc """
  Maps body momentum to wheel coordinates. Each minimax region stores a
  normalized facet normal and a linear allocation, or a smaller planar fan.
  The same rows map a body torque to the one-sided derivative in that region.
  """
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.MissionAnalysis.Motion.Inertia, as: J
  @eps 1.0e-12
  @basis [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}]

  def prepare(axes, caps, law) do
    unless law in ["minimax", "pseudoinverse"],
      do: raise(ArgumentError, "invalid wheel allocation")

    gram = for e <- @basis, do: body(axes, project(axes, e))
    g = List.to_tuple(gram)
    inv = J.inverse(g)

    if J.norm(g) * J.norm(inv) > 1.0e10,
      do: raise(ArgumentError, "wheel axes must have well-conditioned rank three")

    cond do
      length(axes) == 3 ->
        [a, b, c] = axes

        rows =
          if Enum.all?([V.dot(a, b), V.dot(a, c), V.dot(b, c)], &(abs(&1) < 1.0e-15)) do
            axes
          else
            k = 1 / V.dot(a, V.cross(b, c))
            Enum.map([V.cross(b, c), V.cross(c, a), V.cross(a, b)], &V.scale(&1, k))
          end

        {:unique, rows}

      law == "pseudoinverse" ->
        {:pinv, Enum.map(axes, &J.mul(inv, &1))}

      true ->
        units = for {a, i} <- Enum.with_index(axes), do: {i, a, elem(caps, i)}
        normals = for {i, a, _} <- units, {j, b, _} <- units, i < j, do: normal(a, b)
        {:minimax, fan(units, normals, %{}, nil)}
    end
  end

  def body(axes, h), do: body(axes, h, 0, {0.0, 0.0, 0.0})
  defp body([], _, _, v), do: v
  defp body([a | as], h, i, v), do: body(as, h, i + 1, V.add(v, V.scale(a, elem(h, i))))
  def project(rows, v), do: List.to_tuple(for row <- rows, do: V.dot(row, v))

  def momentum({:pinv, rows}, v, h, old) do
    delta = V.subtract(v, old)
    List.to_tuple(for {row, i} <- Enum.with_index(rows), do: elem(h, i) + V.dot(row, delta))
  end

  def momentum({:unique, rows}, v, _, _), do: project(rows, v)
  def momentum({:minimax, fan}, v, _, _), do: project(select(fan, v), v)
  def torque({:minimax, fan}, v, d, side), do: project(direction(fan, v, V.scale(d, side)), d)
  def torque({_, rows}, _, d, _), do: project(rows, d)

  # Take a small difference before the cross product for nearly parallel
  # axes, so normalization does not amplify cancellation in the normal.
  defp normal(a, b) do
    if V.dot(a, b) > 0, do: V.cross(a, V.subtract(b, a)), else: V.cross(a, V.add(b, a))
  end

  # For each facet subtract its saturated generators before resolving the
  # residual in its span. Pull every linear functional back to body coordinates.
  defp fan(units, normals, fixed, plane) do
    for normal <- normals, V.norm(normal) > @eps, uniq: true do
      n = V.scale(normal, 1 / V.norm(normal))
      {free, bound} = Enum.split_with(units, fn {_, a, _} -> abs(V.dot(a, n)) <= @eps end)
      support = Enum.sum(for {_, a, h} <- bound, do: h * abs(V.dot(a, n)))
      gauge = V.scale(residual(n, fixed), 1 / support)

      fixed =
        Enum.reduce(bound, fixed, fn {i, a, h}, acc ->
          Map.put(acc, i, {a, V.scale(gauge, if(V.dot(a, n) > 0, do: h, else: -h))})
        end)

      region =
        case {plane, free} do
          {nil, [{i, a, _}, {j, b, _}]} ->
            u = V.cross(b, n)
            v = V.cross(n, a)

            fixed
            |> Map.put(i, {a, V.scale(residual(u, fixed), 1 / V.dot(u, a))})
            |> Map.put(j, {b, V.scale(residual(v, fixed), 1 / V.dot(v, b))})
            |> rows()

          {nil, _} ->
            fan(free, Enum.map(free, fn {_, a, _} -> V.cross(n, a) end), fixed, n)

          {_, [{_, axis, _} | _]} ->
            sum = Enum.sum(for {_, _, h} <- free, do: h)
            r = residual(axis, fixed)

            Enum.reduce(free, fixed, fn {i, a, h}, acc ->
              Map.put(acc, i, {a, V.scale(r, V.dot(axis, a) * h / sum)})
            end)
            |> rows()
        end

      {gauge, region}
    end
  end

  defp rows(map), do: {:rows, for(i <- 0..(map_size(map) - 1), do: elem(map[i], 1))}

  defp residual(v, fixed),
    do: Enum.reduce(fixed, v, fn {_, {a, row}}, r -> V.subtract(r, V.scale(row, V.dot(v, a))) end)

  def transform({:rows, rows}, j), do: {:rows, Enum.map(rows, &J.mul(j, &1))}
  def transform(fan, j), do: for({g, r} <- fan, do: {J.mul(j, g), transform(r, j)})
  def select({:rows, rows}, _), do: rows
  def select(fan, v), do: select(best(fan, v, -1, nil), v)
  defp best([], _, _, r), do: r

  defp best([{g, r} | rest], v, m, winner) do
    x = abs(V.dot(g, v))
    if x > m, do: best(rest, v, x, r), else: best(rest, v, m, winner)
  end

  defp direction({:rows, rows}, _, _), do: rows

  defp direction(fan, v, d) do
    # At the origin use the torque ray. Else choose the steepest active
    # signed gauge along the outgoing (or time-reversed incoming) ray.
    peak = Enum.max(for {g, _} <- fan, do: abs(V.dot(g, v)))

    if peak <= @eps do
      select(fan, d)
    else
      {_, region} =
        fan
        |> Enum.filter(fn {g, _} -> abs(V.dot(g, v)) >= peak * (1 - @eps) end)
        |> Enum.max_by(fn {g, _} -> if V.dot(g, v) < 0, do: -V.dot(g, d), else: V.dot(g, d) end)

      direction(region, v, d)
    end
  end
end
