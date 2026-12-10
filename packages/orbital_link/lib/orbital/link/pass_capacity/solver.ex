defmodule Orbital.Link.PassCapacity.Solver do
  @moduledoc false
  alias Orbital.Link.Transmission

  def integrate(sample, frontier, binding, policy, controls) do
    start = binding["starts_at_s"]
    stop = binding["ends_at_s"]
    step = controls["max_step_s"]
    tolerance = controls["time_tolerance_s"]
    count = ceil((stop - start) / step)
    times = for i <- 0..(count - 1), start + i * step < stop, do: start + i * step
    times = times ++ [stop]
    samples = Map.new(times, &{&1, sample.(&1)})
    pairs = Enum.zip(times, tl(times))

    visible = fn {el, _} -> el >= policy["minimum_elevation_deg"] end

    samples =
      Enum.reduce(pairs, samples, fn {a, b}, cache ->
        left = visible.(Map.fetch!(cache, a))

        if left == visible.(Map.fetch!(cache, b)) do
          cache
        else
          {_edge, cache} = bisect(a, b, left, visible, tolerance, sample, cache)
          cache
        end
      end)

    times = Enum.sort(Map.keys(samples))
    pairs = Enum.zip(times, tl(times))
    bins = dwell(pairs, samples, policy["minimum_elevation_deg"])

    {winner, samples} =
      Enum.reduce(0..(tuple_size(frontier.rows) - 1), {nil, samples}, fn index, {best, cache} ->
        row = Transmission.row(frontier, index)
        closes = fn {_el, cn0} -> is_number(cn0) and cn0 >= row.closure_c_n0_db_hz end

        {intervals, cache} = closed_intervals(pairs, cache, closes, tolerance, sample)
        segments = usable_segments(intervals, row, policy["acquisition_s"])
        bits = supported_bits(segments)
        candidate = {bits, row, segments}
        {if(best == nil or bits > elem(best, 0), do: candidate, else: best), cache}
      end)

    {bits, row, segments} = winner
    observed = for {t, {_, cn0}} <- samples, is_number(cn0), do: {cn0 - row.closure_c_n0_db_hz, t}

    %{
      "segments" => segments,
      "supported_bits" => bits,
      "symbol_rate_sps" => row.symbol_rate_sps,
      "status" => if(bits > 0, do: "supported", else: "no_usable_interval"),
      "evaluation_count" => map_size(samples),
      "observed_margin_db" => extrema(observed),
      "elevation_dwell_s" => bins
    }
  end

  defp closed_intervals(pairs, cache, closes, tolerance, sample) do
    Enum.reduce(pairs, {[], cache}, fn {a, b}, {intervals, cache} ->
      left = closes.(Map.fetch!(cache, a))
      right = closes.(Map.fetch!(cache, b))

      cond do
        left and right ->
          {append(intervals, a, b), cache}

        left == right ->
          {intervals, cache}

        true ->
          {edge, cache} = bisect(a, b, left, closes, tolerance, sample, cache)

          intervals =
            if left, do: append(intervals, a, edge), else: append(intervals, edge, b)

          {intervals, cache}
      end
    end)
  end

  defp usable_segments(intervals, row, acquisition) do
    for {a, b} <- Enum.reverse(intervals),
        usable = a + acquisition,
        usable < b do
      %{
        "closure_start_s" => a,
        "starts_at_s" => usable,
        "ends_at_s" => b,
        "information_rate_bps" => row.information_rate_bps,
        "symbol_rate_sps" => row.symbol_rate_sps
      }
    end
  end

  def supported_bits(segments),
    do:
      Enum.reduce(segments, 0.0, fn s, acc ->
        acc + (s["ends_at_s"] - s["starts_at_s"]) * s["information_rate_bps"]
      end)

  defp append(intervals, a, b) when a >= b, do: intervals
  defp append([{first, a} | rest], a, b), do: [{first, b} | rest]
  defp append(intervals, a, b), do: [{a, b} | intervals]

  defp bisect(a, b, left, closes, tolerance, sample, cache) do
    mid = a + (b - a) / 2

    if b - a <= tolerance or mid == a or mid == b do
      # Return the last known closing side, including at a grazing contact.
      {if(left, do: a, else: b), cache}
    else
      value = Map.get_lazy(cache, mid, fn -> sample.(mid) end)
      cache = Map.put(cache, mid, value)

      if closes.(value) == left,
        do: bisect(mid, b, left, closes, tolerance, sample, cache),
        else: bisect(a, mid, left, closes, tolerance, sample, cache)
    end
  end

  defp extrema([]), do: %{}

  defp extrema(values) do
    {lo, t0} = Enum.min(values)
    {hi, t1} = Enum.max(values)
    %{"minimum_db" => lo, "minimum_at_s" => t0, "maximum_db" => hi, "maximum_at_s" => t1}
  end

  # Integrate occupancy exactly for the piecewise-linear coarse elevation trace.
  defp dwell(pairs, samples, mask) do
    Enum.reduce(pairs, Tuple.duplicate(0.0, 18), fn {a, b}, bins ->
      {e0, _} = Map.fetch!(samples, a)
      {e1, _} = Map.fetch!(samples, b)
      low = min(e0, e1)
      high = max(e0, e1)

      cond do
        high < mask ->
          bins

        high == low ->
          i = min(17, floor(high / 5))
          put_elem(bins, i, elem(bins, i) + (b - a))

        true ->
          first = min(17, floor(max(low, mask) / 5))
          last = min(17, floor(high / 5))

          Enum.reduce(first..last, bins, fn i, acc ->
            span = min(high, 5 * i + 5) - max(max(low, mask), 5 * i)
            put_elem(acc, i, elem(acc, i) + (b - a) * max(span, 0) / (high - low))
          end)
      end
    end)
    |> Tuple.to_list()
  end
end
