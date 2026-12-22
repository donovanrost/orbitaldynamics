defmodule Orbital.MissionAnalysis.Scheduling.Coverage do
  @moduledoc "Sampled coverage from piecewise bookings. No interpolation across a membership change."

  def fields,
    do:
      ~w(gaps longest_gap_s shortfall_s handovers met covered_s time_at_target_s credited_s effective_s coverage_fraction requested_fraction min_margin min_ratio surplus_beam_s)

  def validate!(c, r) do
    g = c["max_gap_s"]

    unless (g == :null or (is_number(g) and g >= 0)) and
             is_number(c["max_shortfall_s"]) and c["max_shortfall_s"] >= 0 and
             is_integer(c["handover_overlap_s"]) and c["handover_overlap_s"] in 0..86400 and
             hd(hd(c["intervals"])) == r.starts_at_s and
             List.last(List.last(c["intervals"])) == r.ends_at_s do
      raise ArgumentError, "invalid coverage limits or bounds"
    end

    Enum.reduce(c["intervals"], nil, fn [a, b], last ->
      unless is_number(a) and is_number(b) and b > a and (is_nil(last) or a > last),
        do: raise(ArgumentError, "invalid coverage intervals")

      b
    end)

    Enum.sum(for [a, b] <- c["intervals"], do: b - a)
  end

  def pair(p, t),
    do: {elem(p.values, round(t - p.origin)), elem(p.values, round(t - p.origin) + 1)}

  def enough?(passes, t, target) do
    {l, r} =
      Enum.reduce(passes, {0.0, 0.0}, fn p, {l, r} ->
        if p.start <= t and t < p.stop do
          {x, y} = pair(p, t)
          {l + x, r + y}
        else
          {l, r}
        end
      end)

    min(l, r) >= target
  end

  def from_spans(spans) do
    for span <- spans, c <- span["contributors"] do
      ts = span["times_s"]

      %{
        start: hd(ts),
        origin: hd(ts),
        stop: List.last(ts),
        id: c["activity_id"],
        asset: c["asset_id"],
        values: List.to_tuple(c["values"])
      }
    end
  end

  def measure(c, passes, target) do
    passes = Enum.sort_by(passes, & &1.asset)

    ends =
      Map.new(Enum.group_by(passes, & &1.id), fn {id, ps} ->
        {id, Enum.max_by(ps, & &1.stop).stop}
      end)

    cuts = Enum.sort(Enum.uniq(Enum.flat_map(passes, &[&1.start, &1.stop])))

    steps =
      for [l, r] <- Enum.chunk_every(cuts, 2, 1, :discard),
          ps = Enum.filter(passes, &(&1.start <= l and &1.stop >= r)),
          ps != [],
          i <- 0..(ceil(r - l) - 1),
          t = l + i,
          u = min(t + 1, r) do
        values = Enum.map(ps, &pair(&1, t))
        {x, y} = Enum.reduce(values, {0.0, 0.0}, fn {a, b}, {m, n} -> {a + m, b + n} end)
        spare = Enum.count(values, fn {a, b} -> min(x - a, y - b) >= target end)
        {t, u, min(x, y), spare * (u - t)}
      end

    lit = Enum.filter(steps, &(elem(&1, 2) >= target))
    starts = MapSet.new(lit, &elem(&1, 0))
    stops = MapSet.new(lit, &elem(&1, 1))
    departures = MapSet.new(Map.values(ends))
    v = c["handover_overlap_s"]

    handovers =
      for e <- Enum.sort(departures), MapSet.member?(starts, e) and MapSet.member?(stops, e) do
        continuing = Enum.filter(passes, &(ends[&1.id] > e))
        ok = Enum.all?(1..v//1, &enough?(continuing, e - &1, target))
        %{"at_s" => e, "overlap_met" => ok}
      end

    gaps =
      for [a, b] <- c["intervals"], reduce: [] do
        acc ->
          {last, gaps} =
            Enum.reduce(lit, {a, acc}, fn {t, u, _, _}, {last, gaps} ->
              if t >= a and u <= b,
                do: {u, gap(last, t, a, b, departures, gaps)},
                else: {last, gaps}
            end)

          gap(last, b, a, b, departures, gaps)
      end
      |> Enum.reverse()

    duration = Enum.sum(for [a, b] <- c["intervals"], do: b - a)

    requested =
      case c["requested"] do
        [x, y] when is_number(x) -> y - x
        ranges -> Enum.sum_by(ranges, fn [x, y] -> y - x end)
      end

    missing = Enum.sum_by(gaps, & &1["length_s"])
    covered = duration - missing
    longest = Enum.max(Enum.map(gaps, & &1["length_s"]), fn -> 0 end)
    low = Enum.min(Enum.map(lit, &elem(&1, 2)), fn -> nil end)

    %{
      "gaps" => gaps,
      "longest_gap_s" => longest,
      "shortfall_s" => missing,
      "handovers" => handovers,
      "met" =>
        (c["max_gap_s"] == :null or longest <= c["max_gap_s"]) and missing <= c["max_shortfall_s"] and
          Enum.all?(handovers, & &1["overlap_met"]),
      "covered_s" => covered,
      "time_at_target_s" => covered,
      "credited_s" => covered,
      "effective_s" => duration,
      "coverage_fraction" => covered / duration,
      "requested_fraction" => covered / requested,
      "min_margin" => if(low, do: low - target, else: :null),
      "min_ratio" => if(low, do: low / target, else: :null),
      "surplus_beam_s" => Enum.sum_by(lit, &elem(&1, 3))
    }
  end

  defp gap(t, u, _, _, _, acc) when t >= u, do: acc

  defp gap(t, u, a, b, ends, acc) do
    kind =
      cond do
        t == a -> "start"
        u == b -> "end"
        MapSet.member?(ends, t) -> "handover"
        true -> "interior"
      end

    [%{"from" => t, "to" => u, "length_s" => u - t, "kind" => kind} | acc]
  end
end
