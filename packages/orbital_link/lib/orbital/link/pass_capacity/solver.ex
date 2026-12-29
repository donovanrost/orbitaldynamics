defmodule Orbital.Link.PassCapacity.Solver do
  @moduledoc false
  alias Orbital.Link.PassCapacity.Native

  def integrate(sample, frontier, binding, policy, controls) do
    start = binding["starts_at_s"]
    stop = binding["ends_at_s"]
    step = controls["max_step_s"]
    tolerance = controls["time_tolerance_s"]
    count = ceil((stop - start) / step)

    # Rust verifies the grid epochs. Invoke providers before deduplication as
    # distinct steps can round to the same epoch near the end of a contact.
    samples = for i <- 0..(count - 1), t = start + i * step, t < stop, do: observe(sample, t)
    samples = samples ++ [observe(sample, stop)]

    rows =
      for {threshold, rs, rate, width, _} <- Tuple.to_list(frontier.rows),
          do: {threshold, rs, rate, width}

    settings =
      {start / 1, stop / 1, step / 1, tolerance / 1, policy["minimum_elevation_deg"] / 1,
       policy["acquisition_s"] / 1}

    # Keep all normal-scheduler phases within one total observation budget.
    if count < 256 and length(rows) <= 4 do
      Native.start_small(settings, rows, samples) |> drive(sample, {tolerance, 255 - count})
    else
      Native.start(settings, rows, samples) |> drive(sample, {tolerance, -1})
    end
  end

  defp observe(sample, t) do
    {el, cn0} = sample.(t)
    {t / 1, el / 1, if(is_number(cn0), do: cn0 / 1)}
  end

  defp drive({:done, {rs, rate, bits, count}, extrema, dwell, intervals}, _, _) do
    segments =
      for {a, start, stop} <- intervals do
        %{
          "closure_start_s" => a,
          "starts_at_s" => start,
          "ends_at_s" => stop,
          "information_rate_bps" => rate,
          "symbol_rate_sps" => rs
        }
      end

    %{
      "segments" => segments,
      "supported_bits" => bits,
      "symbol_rate_sps" => rs,
      "status" => if(bits > 0, do: "supported", else: "no_usable_interval"),
      "evaluation_count" => count,
      "observed_margin_db" => margins(extrema),
      "elevation_dwell_s" => dwell
    }
  end

  defp drive(:arithmetic, _, _), do: raise(ArithmeticError)
  defp drive(:invalid, _, _), do: raise(ArgumentError, "invalid pass samples")

  defp drive({phase, pending, brackets}, sample, {tolerance, remaining}) do
    # Midpoints are strictly inside adjacent sorted epochs, so only probes
    # from this phase can be reused (notably by another clock).
    {_, probes} =
      Enum.reduce(brackets, {%{}, []}, fn {a, b, left, threshold}, acc ->
        probe(a, b, left, {phase, threshold}, tolerance, sample, acc)
      end)

    budget = remaining - length(probes)

    next =
      if budget >= 0,
        do: Native.supply_small(pending, Enum.reverse(probes)),
        else: Native.supply(pending, Enum.reverse(probes))

    drive(next, sample, {tolerance, budget})
  end

  defp probe(a, b, left, test, tolerance, sample, {cache, probes} = acc) do
    mid = a + (b - a) / 2

    if b - a <= tolerance or mid == a or mid == b do
      acc
    else
      {obs, next} =
        case cache do
          %{^mid => obs} ->
            {obs, acc}

          _ ->
            obs = observe(sample, mid)
            {obs, {Map.put(cache, mid, obs), [obs | probes]}}
        end

      if accepts?(test, obs) == left,
        do: probe(mid, b, left, test, tolerance, sample, next),
        else: probe(a, mid, left, test, tolerance, sample, next)
    end
  end

  defp accepts?({:visibility, mask}, {_, el, _}), do: el >= mask
  defp accepts?({:closure, threshold}, {_, _, v}), do: is_number(v) and v >= threshold

  defp margins(nil), do: %{}

  defp margins({lo, t0, hi, t1}),
    do: %{"minimum_db" => lo, "minimum_at_s" => t0, "maximum_db" => hi, "maximum_at_s" => t1}
end
