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
