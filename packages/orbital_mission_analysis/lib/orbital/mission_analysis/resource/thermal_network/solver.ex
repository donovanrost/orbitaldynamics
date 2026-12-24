defmodule Orbital.MissionAnalysis.Resource.ThermalNetwork.Solver do
  @moduledoc false
  alias Orbital.MissionAnalysis.Resource.Thermal

  # Alexander's two-stage, stiffly accurate SDIRK. A frozen Jacobian is
  # factored once for both stages. The diagonal is positive and the matrix
  # is strictly column dominant before division by the capacities.
  @g 0.2928932188134524
  def solve([{c, q, k, s, r}], [], [t], dt, _, _) when r == 0 do
    {y, m} = Thermal.evolve(t, q, k, c, s, dt)
    {:ok, [y], m["integrated_rejected_heat_j"], 0, [{0.0, dt, [t], [y], :analytic, {c, q, k, s}}]}
  end

  def solve(nodes, edges, t, dt, tol, budget) do
    system = {nodes, edges, 0..(length(nodes) - 1)}
    advance(system, t, 0.0, dt, dt, tol, budget, 0, 0.0, [])
  end

  defp advance(_, t, a, stop, _, _, _, tries, loss, steps) when a == stop,
    do: {:ok, t, loss, tries, Enum.reverse(steps)}

  defp advance(_, _, _, _, _, _, 0, _, _, _), do: :unknown

  defp advance(sys, t, a, stop, h, tol, left, tries, loss, steps) do
    half = h / 2

    case trial(sys, t, h, tol) do
      {mid, y, l1, l2, error} when error <= tol ->
        f0 = rates(sys, t)
        fm = rates(sys, mid)
        f1 = rates(sys, y)
        next = if h == stop - a, do: stop, else: a + h
        steps = [{a + half, half, mid, y, fm, f1}, {a, half, t, mid, f0, fm} | steps]

        advance(
          sys,
          y,
          next,
          stop,
          min(stop - next, if(error < tol / 8, do: 2 * h, else: h)),
          tol,
          left - 1,
          tries,
          loss + l1 + l2,
          steps
        )

      _ ->
        advance(sys, t, a, stop, half, tol, left - 1, tries + 1, loss, steps)
    end
  end

  defp trial(sys, t, h, tol) do
    {full, _} = step(sys, t, h, tol)
    {mid, l1} = step(sys, t, h / 2, tol)
    {y, l2} = step(sys, mid, h / 2, tol)
    error = Enum.zip_with(y, full, &abs(&1 - &2)) |> Enum.max()
    {mid, y, l1, l2, error / 3}
  rescue
    ArithmeticError -> :retry
  catch
    :retry -> :retry
  end

  defp step(sys, t, h, tol) do
    d = h * @g
    lu = factor(sys, t, d)
    p = stage(sys, t, t, d, lu, tol, 8)
    base = Enum.zip_with(t, rates(sys, p), &(&1 + h * (1 - @g) * &2))
    y = stage(sys, base, p, d, lu, tol, 8)
    {y, h * ((1 - @g) * loss(sys, p) + @g * loss(sys, y))}
  end

  defp stage(_, _, _, _, _, _, 0), do: throw(:retry)

  defp stage(sys, base, x, d, lu, tol, left) do
    residual = Enum.zip_with([base, rates(sys, x), x], fn [b, f, t] -> b + d * f - t end)
    delta = substitute(lu, residual)
    y = Enum.zip_with(x, delta, &+/2)
    if Enum.any?(y, &(&1 <= 0)), do: throw(:retry)

    if Enum.all?(delta, &(abs(&1) <= min(1.0e-10, tol * 0.001))),
      do: y,
      else: stage(sys, base, y, d, lu, tol, left - 1)
  end

  defp fourth(t), do: t * t * (t * t)
  defp reject({_, _, k, s, r}, t), do: k * (t - s) + r * fourth(t)
  defp loss({nodes, _, _}, t), do: Enum.zip_with(nodes, t, &reject/2) |> Enum.sum()

  def rates({nodes, edges, _}, t) do
    values = List.to_tuple(t)

    watts =
      Enum.zip_with(nodes, t, fn {_, q, _, _, _} = node, x -> q - reject(node, x) end)
      |> List.to_tuple()

    watts =
      Enum.reduce(edges, watts, fn {i, j, g, r}, w ->
        x = elem(values, i)
        y = elem(values, j)
        f = g * (x - y) + r * (fourth(x) - fourth(y))
        w |> put_elem(i, elem(w, i) - f) |> put_elem(j, elem(w, j) + f)
      end)

    Enum.zip_with(nodes, Tuple.to_list(watts), fn {c, _, _, _, _}, w -> w / c end)
  end

  defp cube(t), do: t * t * t

  defp factor({nodes, edges, indices}, t, d) do
    ts = List.to_tuple(t)

    rows =
      Enum.with_index(nodes, fn {c, _, k, _, r}, i ->
        put_elem(
          :erlang.make_tuple(length(nodes), 0.0),
          i,
          c + d * (k + 4 * r * cube(elem(ts, i)))
        )
      end)
      |> List.to_tuple()

    rows =
      Enum.reduce(edges, rows, fn {i, j, g, r}, a ->
        u = d * (g + 4 * r * cube(elem(ts, i)))
        v = d * (g + 4 * r * cube(elem(ts, j)))
        a |> add(i, i, u) |> add(j, j, v) |> add(i, j, -v) |> add(j, i, -u)
      end)

    a =
      Enum.reduce(indices, rows, fn i, a ->
        Enum.reduce((i + 1)..indices.last//1, a, fn j, a ->
          b = elem(elem(a, j), i) / elem(elem(a, i), i)

          row =
            Enum.reduce((i + 1)..indices.last//1, put_elem(elem(a, j), i, b), fn k, row ->
              put_elem(row, k, elem(row, k) - b * elem(elem(a, i), k))
            end)

          put_elem(a, j, row)
        end)
      end)

    {a, nodes, indices}
  end

  defp add(a, i, j, x) do
    row = elem(a, i)
    put_elem(a, i, put_elem(row, j, elem(row, j) + x))
  end

  defp substitute({a, nodes, indices}, rhs) do
    b = Enum.zip_with(nodes, rhs, fn {c, _, _, _, _}, v -> c * v end) |> List.to_tuple()
    b = Enum.reduce(indices, b, fn i, b -> reduce_row(a, b, i, 0..(i - 1)//1, 1.0) end)

    Enum.reduce(indices.last..0//-1, b, fn i, b ->
      reduce_row(a, b, i, (i + 1)..indices.last//1, elem(elem(a, i), i))
    end)
    |> Tuple.to_list()
  end

  defp reduce_row(a, b, i, js, pivot) do
    row = elem(a, i)
    v = Enum.reduce(js, elem(b, i), fn j, v -> v - elem(row, j) * elem(b, j) end)
    put_elem(b, i, v / pivot)
  end
end
