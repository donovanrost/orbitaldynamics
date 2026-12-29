defmodule Orbital.DataStorage.FrozenLatency do
  @moduledoc false

  def summary([]), do: %{"known_bit" => 0.0}

  def summary(pieces) do
    ranges = Enum.map(pieces, fn {a, b, mass} -> {min(a, b), max(a, b), mass} end)

    edges =
      ranges
      |> Enum.flat_map(fn {low, high, _} -> [low, high] end)
      |> Enum.uniq()
      |> Enum.sort()
      |> List.to_tuple()

    total = Enum.sum(for {_, _, mass} <- ranges, do: mass)
    moment = Enum.sum(for {low, high, mass} <- ranges, do: mass * (low + high) / 2)

    %{
      "known_bit" => total,
      "min_s" => elem(edges, 0),
      "max_s" => elem(edges, tuple_size(edges) - 1),
      "mean_s" => moment / total,
      "p50_s" => quantile(edges, ranges, 0.5 * total),
      "p90_s" => quantile(edges, ranges, 0.9 * total),
      "p99_s" => quantile(edges, ranges, 0.99 * total)
    }
  end

  # Search the knots of the piecewise linear CDF. Summing bounded mass fractions
  # avoids cancellation between very large densities on almost-constant delays.
  defp quantile(edges, ranges, target) do
    i = bracket(edges, ranges, target, 0, tuple_size(edges) - 1)
    high = elem(edges, i)

    if i == 0 do
      high
    else
      low = elem(edges, i - 1)
      lower_mass = cdf(ranges, low, true)
      upper_mass = cdf(ranges, high, false)

      if target >= upper_mass,
        do: high,
        else: low + (high - low) * ((target - lower_mass) / (upper_mass - lower_mass))
    end
  end

  defp bracket(_, _, _, i, i), do: i

  defp bracket(edges, ranges, target, low, high) do
    mid = div(low + high, 2)

    if cdf(ranges, elem(edges, mid), true) >= target,
      do: bracket(edges, ranges, target, low, mid),
      else: bracket(edges, ranges, target, mid + 1, high)
  end

  defp cdf(ranges, x, inclusive) do
    Enum.reduce(ranges, 0.0, fn {low, high, mass}, sum ->
      cond do
        low == high and low == x -> if inclusive, do: sum + mass, else: sum
        x >= high -> sum + mass
        x <= low -> sum
        true -> sum + mass * ((x - low) / (high - low))
      end
    end)
  end
end
