defmodule Orbital.MissionAnalysis.Support.SampleMesh do
  @moduledoc false

  # Uniform epochs are always calculated from the original segment origin.
  # Only the mandatory boundaries and the cursor are resident.
  def epochs(start, stop, step, boundaries, kind) do
    edges =
      [start, stop | boundaries]
      |> Enum.filter(&(&1 >= start and &1 <= stop))
      |> Enum.sort()
      |> Enum.dedup_by(&(&1 * 1.0))

    last_tick = ceil((stop - start) / step)

    Stream.unfold({0, edges, start}, fn cursor ->
      advance(cursor, start, stop, step, last_tick, kind)
    end)
  end

  # Keep every phase edge and the original prefix. For a regular grid the
  # uniform ticks are distinct. Locate the two cuts by the very comparisons
  # used by advance/6, including epochs rounded onto an edge.
  def certified_suffix(start, stop, step, boundaries, from) do
    last = ceil((stop - start) / step)
    tick = fn i -> start + i * step end
    first = cut(0, last + 1, fn i -> tick.(i) > from end)
    limit = cut(first, last + 1, fn i -> tick.(i) >= stop end)

    edges =
      [stop | boundaries]
      |> Enum.filter(&(&1 > from and &1 <= stop))
      |> Enum.sort()
      |> Enum.dedup_by(&(&1 * 1.0))

    retained =
      Enum.count(edges, fn edge ->
        i = cut(first, limit, fn i -> tick.(i) >= edge end)
        i < limit and tick.(i) == edge
      end)

    prefix = epochs(start, stop, step, boundaries, :path) |> Stream.take_while(&(&1 <= from))
    {Stream.concat(prefix, edges), limit - first - retained}
  end

  defp cut(lo, lo, _), do: lo

  defp cut(lo, hi, predicate) do
    mid = div(lo + hi, 2)
    if predicate.(mid), do: cut(lo, mid, predicate), else: cut(mid + 1, hi, predicate)
  end

  defp advance({_index, [], _}, _, _, _, _, _), do: nil

  defp advance({index, [edge | rest] = edges, previous}, start, stop, step, last_tick, kind) do
    tick = start + index * step

    cond do
      index > last_tick or tick > edge ->
        {edge, {index, rest, edge}}

      tick == edge ->
        {edge, {index + 1, rest, edge}}

      kind == :resource and
          (no_midpoint?(previous, tick) or no_midpoint?(tick, edge)) ->
        advance({index + 1, edges, previous}, start, stop, step, last_tick, kind)

      true ->
        {tick, {index + 1, edges, previous}}
    end
  end

  defp no_midpoint?(a, b) do
    mid = a + (b - a) / 2
    mid <= a or mid >= b
  end
end
