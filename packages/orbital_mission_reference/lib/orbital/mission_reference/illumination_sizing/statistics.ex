defmodule Orbital.MissionReference.IlluminationSizing.Statistics do
  @moduledoc false

  # The two endpoints can have different optimal subsets. Relax membership
  # before taking the worse prefix, and never join disconnected windows.
  def steps(samples) do
    for [{a, {n, _, _, _, _, _}}, {b, {m, _, _, _, _, _}}] <-
          Enum.chunk_every(samples, 2, 1, :discard),
        do: {if(min(n, m) == 0, do: 0, else: max(n, m)), b - a}
  end

  def component(samples, trace) do
    durations = steps(samples)
    hist = Enum.reduce(durations, %{}, fn {n, dt}, acc -> Map.update(acc, n, dt, &(&1 + dt)) end)
    counts = for {_, {_, k, _, _, _, _}} <- samples, k > 0, do: k

    summary = %{
      "start_s" => elem(hd(samples), 0),
      "stop_s" => elem(List.last(samples), 0),
      "samples" => length(samples),
      "minimum_w_m2" => Enum.min(for {_, {_, _, _, x, _, _}} <- samples, do: x),
      "invalid_mirror_visits" => Enum.sum(for {_, {_, _, _, _, n, _}} <- samples, do: n),
      "near_threshold_samples" => Enum.count(samples, fn {_, {_, _, _, _, _, flag}} -> flag end),
      "uncovered_s" => Map.get(hist, 0, 0.0),
      "required_prefix" => if(Map.has_key?(hist, 0), do: :null, else: Enum.max(Map.keys(hist)))
    }

    summary =
      if trace,
        do:
          Map.put(summary, "series", for({t, {n, k, e, x, _, _}} <- samples, do: [t, n, k, e, x])),
        else: summary

    {summary, hist, counts}
  end

  def band(sites, total, checkpoints) do
    components = Enum.flat_map(sites, & &1.components)
    times = for {_, h, _} <- components, {n, dt} <- h, do: {n, dt}
    seconds = Enum.sum_by(times, &elem(&1, 1))
    ks = Enum.flat_map(components, &elem(&1, 2)) |> Enum.sort()
    rows = Enum.map(sites, & &1.row)
    ns = for %{"required_prefix" => n} <- rows, is_integer(n), do: n
    rejected = Enum.count(rows, &(&1["status"] == "rejected"))
    reachable = length(ns)

    curve =
      for n <- Enum.sort(Enum.uniq([total | checkpoints])), n <= total do
        covered = Enum.sum(for {rank, dt} <- times, rank > 0 and rank <= n, do: dt)
        [n, if(seconds > 0, do: min(1.0, covered / seconds), else: :null)]
      end

    %{
      "sites" => rows,
      "effective_s" => seconds,
      "full_layout_n" => total,
      "curve" => curve,
      "reachable" => reachable,
      "rejected" => rejected,
      "unreachable" => length(rows) - reachable - rejected,
      "required_prefix" => if(reachable == length(rows), do: Enum.max(ns), else: :null),
      "reachable_p50" => percentile(Enum.sort(ns), 0.5),
      "reachable_p95" => percentile(Enum.sort(ns), 0.95),
      "reachable_samples" => length(ks),
      "k_median" => percentile(ks, 0.5),
      "k_max" => List.last(ks, :null)
    }
  end

  defp percentile([], _), do: :null
  defp percentile(xs, q), do: Enum.at(xs, ceil(length(xs) * q) - 1)
end
