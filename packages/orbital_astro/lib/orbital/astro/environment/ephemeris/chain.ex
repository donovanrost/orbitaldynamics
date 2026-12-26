defmodule Orbital.Astro.Environment.Ephemeris.Chain do
  @moduledoc false
  alias Orbital.Astro.Environment.Ephemeris.DAF

  # Endpoints have their own selections: two inclusive descriptors can meet,
  # and a higher-priority descriptor can cover only the common instant.
  def pieces(directory, target, observer, lo, hi) do
    partition(directory, lo, hi, fn active, _, _ ->
      resolve(active, directory, target, observer)
    end)
  end

  def partition(directory, lo, hi, resolver) do
    cuts = directory |> Enum.flat_map(&[&1.lo, &1.hi]) |> Enum.filter(&(&1 > lo and &1 < hi))
    points = Enum.sort(Enum.uniq([lo, hi | cuts]))

    spans =
      Enum.flat_map(Enum.chunk_every(points, 2, 1, :discard), fn [a, b] ->
        [{a, a, true, true}, {a, b, false, false}]
      end) ++ [{hi, hi, true, true}]

    spans
    |> Enum.map(fn {a, b, left, right} ->
      # For an open span the descriptor must cover the entire span. This
      # avoids rounding a computed midpoint back onto a closed endpoint.
      active = Enum.filter(directory, &(&1.lo <= a and &1.hi >= b))
      {a, b, left, right, resolver.(active, a, b)}
    end)
    |> Enum.reduce([], fn
      {_, b, _, right, path}, [{a, _, left, _, path} | rest] -> [{a, b, left, right, path} | rest]
      span, acc -> [span | acc]
    end)
    |> Enum.reverse()
  end

  def select([{_, _, _, _, chain}], _), do: chain

  def select([{lo, hi, left, right, chain} | rest], t) do
    if (lo < t or (left and lo == t)) and (t < hi or (right and hi == t)),
      do: chain,
      else: select(rest, t)
  end

  defp resolve(active, directory, target, observer) do
    {targets, target_end} = walk(active, target, [], MapSet.new())
    {observers, observer_end} = walk(active, observer, [], MapSet.new())
    ancestors = MapSet.new([observer_end | Enum.map(observers, & &1.target)])

    common =
      Enum.find(Enum.map(targets, & &1.target) ++ [target_end], &MapSet.member?(ancestors, &1))

    unless common do
      cond do
        Enum.any?(targets, &(&1.target == target_end)) or
            Enum.any?(observers, &(&1.target == observer_end)) ->
          DAF.fail(:ephemeris_cycle)

        Enum.any?(directory, &(&1.target in [target_end, observer_end])) ->
          DAF.fail({:outside_ephemeris_coverage, target, observer})

        true ->
          DAF.fail({:no_ephemeris_path, target, observer})
      end
    end

    prefix(targets, common, 1) ++ prefix(observers, common, -1)
  end

  defp walk(active, id, path, seen) do
    case {MapSet.member?(seen, id), Enum.find(active, &(&1.target == id))} do
      {false, %{} = segment} ->
        walk(active, segment.center, [segment | path], MapSet.put(seen, id))

      _ ->
        {Enum.reverse(path), id}
    end
  end

  defp prefix(path, common, sign) do
    path
    |> Enum.take_while(&(&1.target != common))
    |> Enum.map(fn s ->
      if s.frame != 1, do: DAF.fail({:unsupported_frame, s.frame})

      if s.type not in [2, 3],
        do: DAF.fail({:unsupported_segment_type, s.type, s.target, s.center})

      {sign, s}
    end)
  end
end
