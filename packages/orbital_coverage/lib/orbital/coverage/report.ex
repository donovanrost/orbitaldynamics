defmodule Orbital.Coverage.Report do
  @moduledoc false
  @metrics ~w(accesses coverage_fraction access_mean_s access_max_s revisit_mean_s revisit_max_s max_gap_s time_average_gap_s response_mean_s response_max_s leading_gap_s trailing_gap_s)

  def band(lat, o),
    do: min(floor((lat + 90) / o.band_width_deg), ceil(180 / o.band_width_deg) - 1)

  def build(inputs, rows, results, o, points) do
    raw = Enum.flat_map(results, &elem(&1, 0))

    data =
      Enum.zip_with(rows, raw, fn {lat, lon, w}, {n, values, _} ->
        v =
          case {n, values} do
            {0, [f, _, _, _, _ | tail]} -> [f, :null, :null, :null, :null | tail]
            {1, [f, a, b, _, _ | tail]} -> [f, a, b, :null, :null | tail]
            _ -> values
          end

        List.to_tuple([lat, lon, w, n == 0, n | v])
      end)

    series = Enum.map(results, &elem(&1, 1)) |> Enum.zip_with(&combine/1)
    groups = Enum.group_by(data, &band(elem(&1, 0), o))

    bands =
      for {i, cells} <- Enum.sort(groups) do
        lo = i * o.band_width_deg - 90

        %{
          "latitude_deg" => [lo, min(90, lo + o.band_width_deg)],
          "aggregates" => summary(cells),
          "coverage_vs_time" => curve(Enum.at(series, i), cells, points)
        }
      end

    ticks = ceil(o.duration_s / o.output_step_s)
    times = Enum.map(0..(ticks - 1), &(&1 * o.output_step_s)) ++ [o.duration_s]

    report = %{
      "schema" => "grid_coverage.v1",
      "inputs" => inputs,
      "aggregates" => summary(data),
      "bands" => bands,
      "coverage_vs_time" => Map.put(curve(combine(series), data, points), "elapsed_s", times)
    }

    report =
      if o.cells do
        names = ~w(latitude_deg longitude_deg weight never_covered) ++ @metrics

        Map.put(
          report,
          "cells",
          Map.new(Enum.with_index(names), fn {name, i} -> {name, Enum.map(data, &elem(&1, i))} end)
        )
      else
        report
      end

    if o.intervals,
      do:
        Map.put(
          report,
          "intervals",
          Enum.map(raw, fn {_, _, spans} -> Enum.map(spans, &Tuple.to_list/1) end)
        ),
      else: report
  end

  defp combine(rows) do
    {a, b} = Enum.unzip(rows)
    {Enum.zip_with(a, &Enum.sum/1), Enum.zip_with(b, &Enum.sum/1)}
  end

  defp curve({a, b}, cells, points) do
    w = if points, do: weight(cells), else: length(cells)
    fraction = fn xs -> Enum.scan(xs, &+/2) |> Enum.map(&max(0.0, min(1.0, &1 / w))) end
    %{"instantaneous" => fraction.(a), "cumulative" => fraction.(b)}
  end

  defp weight(cells), do: Enum.reduce(cells, 0.0, fn c, w -> w + elem(c, 2) end)

  defp summary(cells) do
    never = Enum.filter(cells, &elem(&1, 3))

    fields =
      Map.new(Enum.with_index(@metrics, 4), fn {name, i} ->
        pairs = for c <- cells, v = elem(c, i), v != :null, do: {v, elem(c, 2)}
        nulls = Enum.filter(cells, &(elem(&1, i) == :null))

        {name,
         Map.merge(distribution(pairs), %{
           "null_count" => length(nulls),
           "null_weight" => weight(nulls)
         })}
      end)

    Map.merge(fields, %{
      "count" => length(cells),
      "weight" => weight(cells),
      "never_covered_count" => length(never),
      "never_covered_weight" => weight(never)
    })
  end

  defp distribution([]),
    do: %{
      "defined_weight" => 0.0,
      "min" => :null,
      "max" => :null,
      "mean" => :null,
      "p50" => :null,
      "p90" => :null,
      "p95" => :null
    }

  defp distribution(pairs) do
    sorted = Enum.sort(pairs)
    {sum, weight} = Enum.reduce(sorted, {0.0, 0.0}, fn {x, w}, {s, n} -> {s + x * w, n + w} end)

    stats = %{
      "defined_weight" => weight,
      "mean" => sum / weight,
      "min" => elem(hd(sorted), 0),
      "max" => elem(List.last(sorted), 0)
    }

    quantiles(sorted, 0.0, weight, [50, 90, 95], stats)
  end

  defp quantiles(_, _, _, [], stats), do: stats

  defp quantiles([{x, w} | tail] = all, cum, total, [p | ps] = levels, stats) do
    if cum + w >= total * (p / 100),
      do: quantiles(all, cum, total, ps, Map.put(stats, "p#{p}", x)),
      else: quantiles(tail, cum + w, total, levels, stats)
  end
end
