defmodule Orbital.Evidence.EventComparison.Matching do
  @moduledoc false
  import Bitwise

  # Keep one advancing cursor per direction. The rank is local to this kind,
  # while source_index always addresses the original list.
  def match(reference, observed, bound) do
    cursors = observed |> Enum.with_index(1) |> Enum.group_by(fn {o, _} -> o.direction end)

    {bands, _} =
      Enum.map_reduce(reference, cursors, fn r, cursors ->
        remaining =
          Map.get(cursors, r.direction, [])
          |> Enum.drop_while(fn {o, _} -> r.epoch_s - o.epoch_s > bound end)

        edges = Enum.take_while(remaining, fn {o, _} -> o.epoch_s - r.epoch_s <= bound end)
        {{r, edges}, Map.put(cursors, r.direction, remaining)}
      end)

    counts =
      for {_, edges} <- bands, {o, _} <- edges, reduce: %{} do
        acc -> Map.update(acc, o.source_index, 1, &(&1 + 1))
      end

    pairs =
      case direct(bands, 0, []) do
        :ambiguous -> optimal(bands, length(observed))
        pairs -> pairs
      end

    {pairs, Map.new(bands, fn {r, edges} -> {r.source_index, length(edges)} end), counts}
  end

  defp direct([], _, acc), do: Enum.reverse(acc)
  defp direct([{_, []} | tail], prev, acc), do: direct(tail, prev, acc)

  defp direct([{r, [{o, j}]} | tail], prev, acc) when j > prev,
    do: direct(tail, j, [{r, o} | acc])

  defp direct(_, _, _), do: :ambiguous

  # A Fenwick tree stores the best chain ending in each observed prefix.
  # Query the previous row only, so two edges cannot reuse a reference.
  # Ties prefer the earliest last reference then earliest last observation,
  # recursively. Never compare entire paths.
  defp optimal(bands, n) do
    tree =
      Enum.reduce(bands, %{}, fn {r, edges}, tree ->
        Enum.reduce(edges, tree, fn {o, j}, next ->
          {{neg_count, cost, _, _}, path} = best(tree, j - 1, {{0, 0, 0, 0}, []})
          score = {neg_count - 1, cost + abs(o.epoch_s - r.epoch_s), r.source_index, j}
          update(next, j, n, {score, [{r, o} | path]})
        end)
      end)

    {_, path} = best(tree, n, {{0, 0, 0, 0}, []})
    Enum.reverse(path)
  end

  defp better(nil, b), do: b
  defp better({x, _} = a, {y, _}) when x < y, do: a
  defp better(_, b), do: b
  defp best(_, 0, acc), do: acc
  defp best(tree, j, acc), do: best(tree, j - band(j, -j), better(tree[j], acc))
  defp update(tree, j, n, _) when j > n, do: tree

  defp update(tree, j, n, value),
    do: update(Map.put(tree, j, better(tree[j], value)), j + band(j, -j), n, value)

  # Mark rows with a nearby event in another ordered stream in linear time.
  def nearby(rows, others, bound, relation) do
    indices = Enum.group_by(others, & &1.direction)

    for {dir, group} <- Enum.group_by(rows, & &1.direction),
        {other, stream} <- indices,
        relation.(dir, other),
        reduce: MapSet.new() do
      found ->
        {hits, _} =
          Enum.reduce(group, {found, stream}, fn row, {hits, cursor} ->
            rest = Enum.drop_while(cursor, &(row.epoch_s - &1.epoch_s > bound))

            case rest do
              [o | _] when o.epoch_s - row.epoch_s <= bound ->
                {MapSet.put(hits, row.source_index), rest}

              _ ->
                {hits, rest}
            end
          end)

        hits
    end
  end
end
