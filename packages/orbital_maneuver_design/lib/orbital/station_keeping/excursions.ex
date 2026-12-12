defmodule Orbital.ManeuverDesign.StationKeeping.Excursions do
  @moduledoc false
  alias Orbital.ManeuverDesign.StationKeeping.Arc

  # Include local extrema as bracket endpoints to catch brief grazing excursions.
  def measure(arc, duration, step, quantities, from \\ 0.0) do
    nodes =
      for t <- Arc.grid(duration - from, step),
          do: {from + t, Arc.state(arc, min(duration, from + t))}

    Map.new(quantities, fn {name, fun, bounds} ->
      samples = Enum.map(nodes, fn {t, s} -> {t, fun.(s)} end)
      value = fn t -> fun.(Arc.state(arc, t)) end

      extrema =
        for [{a, x}, {_, y}, {b, z}] <- Enum.chunk_every(samples, 3, 1, :discard),
            (y > x and y >= z) or (y < x and y <= z) do
          peak(value, a, b, if(y > x, do: 1, else: -1), 24)
        end

      points = Enum.sort(samples ++ extrema)
      {_, minval} = Enum.min_by(points, &elem(&1, 1))
      {_, maxval} = Enum.max_by(points, &elem(&1, 1))

      violations =
        case bounds do
          nil ->
            []

          {lo, hi} ->
            intervals(points, value, lo, -1, arc.origin) ++
              intervals(points, value, hi, 1, arc.origin)
        end

      {name, %{"minimum" => minval, "maximum" => maxval, "excursions" => violations}}
    end)
  end

  def combine(segments) do
    segments
    |> Enum.flat_map(fn segment ->
      for {quantity, obs} <- segment["observations"],
          row <- obs["excursions"],
          do: Map.put(row, "quantity", quantity)
    end)
    |> Enum.group_by(&{&1["quantity"], &1["side"]})
    |> Enum.flat_map(fn {{_, side}, rows} ->
      Enum.reduce(rows, [], fn
        %{"entry_epoch_s" => entry} = row, [%{"exit_epoch_s" => exit_time} = prev | rest]
        when is_number(entry) and is_number(exit_time) and abs(entry - exit_time) <= 1.0e-6 ->
          extreme =
            if side == "upper",
              do: max(row["extreme"], prev["extreme"]),
              else: min(row["extreme"], prev["extreme"])

          [%{prev | "exit_epoch_s" => row["exit_epoch_s"], "extreme" => extreme} | rest]

        row, acc ->
          [row | acc]
      end)
    end)
    |> Enum.sort_by(&{&1["entry_epoch_s"], &1["quantity"], &1["side"]})
  end

  defp peak(fun, a, b, _, 0) do
    t = (a + b) / 2
    {t, fun.(t)}
  end

  defp peak(fun, a, b, d, n) do
    u = (2 * a + b) / 3
    v = (a + 2 * b) / 3
    if d * fun.(u) < d * fun.(v), do: peak(fun, u, b, d, n - 1), else: peak(fun, a, v, d, n - 1)
  end

  defp intervals(points, fun, limit, dir, origin) do
    margin = fn t -> dir * (fun.(t) - limit) end
    [{first, x} | _] = points
    start = if dir * (x - limit) > 0, do: {first, x}

    {open, rows} =
      Enum.reduce(Enum.chunk_every(points, 2, 1, :discard), {start, []}, fn [{a, u}, {b, v}],
                                                                            {open, rows} ->
        ga = dir * (u - limit)
        gb = dir * (v - limit)

        cond do
          ga <= 0 and gb > 0 ->
            {{Arc.root(margin, {a, ga}, {b, gb}), v}, rows}

          ga > 0 and gb <= 0 ->
            {begin, extreme} = open
            {nil, [row(origin, begin, Arc.root(margin, {a, ga}, {b, gb}), extreme, dir) | rows]}

          gb > 0 ->
            {begin, extreme} = open
            {{begin, dir * max(dir * extreme, dir * v)}, rows}

          true ->
            {open, rows}
        end
      end)

    rows =
      case open do
        nil -> rows
        {begin, extreme} -> [row(origin, begin, elem(List.last(points), 0), extreme, dir) | rows]
      end

    Enum.reverse(rows)
  end

  defp row(origin, a, b, extreme, dir),
    do: %{
      "entry_epoch_s" => origin + a,
      "exit_epoch_s" => origin + b,
      "extreme" => extreme,
      "side" => if(dir == 1, do: "upper", else: "lower")
    }
end
