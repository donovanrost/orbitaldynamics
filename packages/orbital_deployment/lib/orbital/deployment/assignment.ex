defmodule Orbital.Deployment.Assignment do
  @moduledoc false

  # Square rows, nil for forbidden edges. Return zero-based columns in row order.
  def solve(rows, :sum) do
    n = length(rows)
    costs = List.to_tuple(Enum.map(rows, &List.to_tuple/1))
    zeros = :erlang.make_tuple(n + 1, 0)

    result =
      Enum.reduce_while(1..n, {zeros, zeros, zeros}, fn i, {u, v, p} ->
        case extend(costs, u, v, put_elem(p, 0, i), 0, [], Enum.to_list(1..n), %{}, 0.0) do
          nil -> {:halt, nil}
          next -> {:cont, next}
        end
      end)

    if result do
      {_, _, p} = result
      Enum.sort_by(1..n, &elem(p, &1)) |> Enum.map(&(&1 - 1))
    end
  end

  def solve(rows, :max) do
    values =
      rows
      |> List.flatten()
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.sort()
      |> List.to_tuple()

    search(rows, values, 0, tuple_size(values) - 1, nil)
  end

  # Hungarian shortest augmenting path. Column zero represents the new row.
  # Distances include prior dual adjustments. Apply the accumulated
  # update once when the augmenting path reaches an unowned column.
  defp extend(costs, u, v, p, j, used, free, slack, distance) do
    i = elem(p, j)
    row = elem(costs, i - 1)
    base = distance - elem(u, i)

    {slack, best} =
      Enum.reduce(free, {slack, nil}, fn k, {labels, best} ->
        cost = elem(row, k - 1)
        label = labels[k]
        d = if cost, do: base + cost - elem(v, k)

        {labels, value} =
          cond do
            label && elem(label, 0) <= d -> {labels, elem(label, 0)}
            d != nil -> {Map.put(labels, k, {d, j}), d}
            true -> {labels, nil}
          end

        if value != nil and
             (best == nil or value < elem(best, 0) or
                (value == elem(best, 0) and elem(p, k) == 0 and elem(p, elem(best, 1)) != 0)) do
          {labels, {value, k}}
        else
          {labels, best}
        end
      end)

    if best do
      {total, k} = best
      used = [{j, distance} | used]

      if elem(p, k) == 0 do
        {u, v} =
          Enum.reduce(used, {u, v}, fn {col, d}, {a, b} ->
            r = elem(p, col)
            delta = total - d
            {put_elem(a, r, elem(a, r) + delta), put_elem(b, col, elem(b, col) - delta)}
          end)

        {u, v, augment(p, k, slack)}
      else
        extend(costs, u, v, p, k, used, List.delete(free, k), slack, total)
      end
    end
  end

  defp augment(p, 0, _), do: p

  defp augment(p, k, path) do
    {_, j} = path[k]
    augment(put_elem(p, k, elem(p, j)), j, path)
  end

  defp search(_, _, lo, hi, best) when lo > hi, do: best

  defp search(rows, values, lo, hi, best) do
    mid = div(lo + hi, 2)

    case match(rows, elem(values, mid)) do
      nil -> search(rows, values, mid + 1, hi, best)
      cols -> search(rows, values, lo, mid - 1, cols)
    end
  end

  def match(rows, limit) do
    edges =
      for row <- rows do
        for {cost, j} <- Enum.with_index(row), is_number(cost) and cost <= limit, do: j
      end
      |> List.to_tuple()

    owners =
      Enum.reduce_while(0..(tuple_size(edges) - 1), %{}, fn i, p ->
        case claim(i, edges, p, MapSet.new()) do
          {:ok, q} -> {:cont, q}
          _ -> {:halt, nil}
        end
      end)

    if owners, do: Enum.sort_by(Map.keys(owners), &owners[&1])
  end

  defp claim(i, edges, p, seen) do
    row = elem(edges, i)

    case Enum.find(row, &(!Map.has_key?(p, &1))) do
      nil ->
        Enum.reduce_while(row, seen, fn j, visited ->
          if MapSet.member?(visited, j) do
            {:cont, visited}
          else
            case claim(p[j], edges, p, MapSet.put(visited, j)) do
              {:ok, q} -> {:halt, {:ok, Map.put(q, j, i)}}
              more -> {:cont, more}
            end
          end
        end)

      j ->
        {:ok, Map.put(p, j, i)}
    end
  end
end
