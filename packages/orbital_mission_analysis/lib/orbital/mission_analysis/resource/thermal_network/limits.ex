defmodule Orbital.MissionAnalysis.Resource.ThermalNetwork.Limits do
  @moduledoc false
  alias Orbital.MissionAnalysis.Resource.{Thermal, ThermalNetwork.Solver}

  def assess(session, nodes, temps, steps, active, start, dt, history) do
    # The Jacobian of the heat rates has nonnegative off-diagonals and
    # nonpositive column sums. Thus sum(C_i |T'_i|) cannot increase.
    speed = Solver.rates({nodes, session.edges, nil}, temps)
    total = Enum.zip_with(nodes, speed, fn {c, _, _, _, _}, v -> c * abs(v) end) |> Enum.sum()

    # The reach bound applies to the exact flow. Check every numerical
    # endpoint too, including the midpoint of each doubled step.
    screens =
      Enum.with_index(session.nodes, fn n, i ->
        t = Enum.at(temps, i)
        bounds = bounds(n, n.id in active)
        reach = dt * total / n.c
        [lo, hi] = n.limits[if(n.id in active, do: "operating", else: "survival")]

        dense =
          t - lo <= reach or hi - t <= reach or
            Enum.any?(steps, fn {_, _, _, y, _, _} ->
              v = Enum.at(y, i)
              v < lo or v > hi
            end)

        {n.id, i, t, bounds, dense}
      end)

    dense = Enum.any?(screens, &elem(&1, 4))

    steps =
      if not session.analytic and dense do
        {dense_steps, _} =
          Enum.map_reduce(steps, speed, fn {a, h, x, y, _, _}, f ->
            g = Solver.rates({nodes, session.edges, nil}, y)
            {{a, h, x, y, f, g}, g}
          end)

        dense_steps
      else
        steps
      end

    rows =
      Enum.map(screens, fn {id, i, t, bounds, dense} ->
        pieces = Enum.flat_map(steps, &pieces(&1, i, dense))

        {lo, hi} =
          Enum.reduce(pieces, {t, t}, fn {_, _, x, y, _}, {l, h} ->
            {min(l, min(x, y)), max(h, max(x, y))}
          end)

        {id, lo, hi, {dense, dense}, bounds, pieces}
      end)

    {dense, summarize(rows, start, history)}
  end

  def bounds(n, operating) do
    for kind <- if(operating, do: ["survival", "operating"], else: ["survival"]),
        [lo, hi] = n.limits[kind],
        {side, sign, value} <- [{"cold", 1, lo}, {"hot", -1, hi}],
        do: {"thermal_#{n.id}_#{kind}_#{side}", sign, value}
  end

  def summarize(rows, start, history) do
    {checks, history} =
      Enum.map_reduce(rows, history, fn {id, lo, hi, {low_dense, high_dense}, bounds, pieces},
                                        history ->
        prev = Map.get(history, id, %{"min_k" => lo, "max_k" => hi, "limits" => %{}})

        {checks, limits} =
          Enum.map_reduce(bounds, prev["limits"], fn {key, sign, value}, limits ->
            margin = sign * (if(sign == 1, do: lo, else: hi) - value)

            old =
              Map.get(limits, key, %{
                "margin_k" => margin,
                "first_crossing_s" => :null,
                "outside_s" => 0.0
              })

            dense = if sign == 1, do: low_dense, else: high_dense

            detail =
              cond do
                margin >= 0 ->
                  old

                is_map(pieces) ->
                  case Map.fetch!(pieces, key) do
                    {duration, first} ->
                      %{old | "outside_s" => duration, "first_crossing_s" => first}

                    duration ->
                      %{old | "outside_s" => duration}
                  end

                true ->
                  outside(pieces, start, sign, value, old)
              end

            detail =
              if margin < old["margin_k"] or not Map.has_key?(old, "method"),
                do:
                  Map.merge(detail, %{
                    "margin_k" => margin,
                    "method" => if(dense, do: "resolved", else: "endpoints")
                  }),
                else: detail

            {Thermal.check(key, margin), Map.put(limits, key, detail)}
          end)

        {checks,
         Map.put(history, id, %{
           "min_k" => min(lo, prev["min_k"]),
           "max_k" => max(hi, prev["max_k"]),
           "limits" => limits
         })}
      end)

    limiting =
      Enum.min_by(Map.keys(history), fn id ->
        Enum.min(Enum.map(history[id]["limits"], fn {_, v} -> v["margin_k"] end))
      end)

    {List.flatten(checks), history, limiting}
  end

  defp outside(pieces, start, sign, value, old) do
    Enum.reduce(pieces, old, fn {a, b, x, y, f}, acc ->
      left = sign * (x - value) < 0
      right = sign * (y - value) < 0

      {from, to} =
        cond do
          left and right -> {a, b}
          left -> {a, root(f, a, b, sign, value, 48)}
          right -> {root(f, a, b, -sign, value, 48), b}
          true -> {nil, nil}
        end

      if from do
        first =
          if acc["first_crossing_s"] == :null, do: start + from, else: acc["first_crossing_s"]

        %{acc | "first_crossing_s" => first, "outside_s" => acc["outside_s"] + (to - from)}
      else
        acc
      end
    end)
  end

  defp root(_, a, b, _, _, 0), do: (a + b) / 2

  defp root(f, a, b, s, v, n) do
    m = (a + b) / 2
    if s * (f.(m) - v) < 0, do: root(f, m, b, s, v, n - 1), else: root(f, a, m, s, v, n - 1)
  end

  defp pieces({a, h, x, y, _, _}, i, false), do: [{a, a + h, Enum.at(x, i), Enum.at(y, i), nil}]

  defp pieces({a, h, [x], [y], :analytic, {c, q, k, s}}, _, true),
    do: [{a, a + h, x, y, fn t -> elem(Thermal.evolve(x, q, k, c, s, t - a), 0) end}]

  defp pieces({a, h, xs, ys, fs, gs}, i, true) do
    x = Enum.at(xs, i)
    y = Enum.at(ys, i)
    b = h * Enum.at(fs, i)
    e = h * Enum.at(gs, i)
    c = 3 * (y - x) - 2 * b - e
    d = b + e - 2 * (y - x)

    f = fn t ->
      u = (t - a) / h
      x + u * (b + u * (c + u * d))
    end

    disc = c * c - 3 * d * b

    roots =
      cond do
        d == 0 and c != 0 ->
          [-b / (2 * c)]

        d == 0 or disc <= 0 ->
          []

        true ->
          z = if c >= 0, do: -c - :math.sqrt(disc), else: -c + :math.sqrt(disc)
          [z / (3 * d), b / z]
      end

    mid = for u <- Enum.sort(roots), u > 0 and u < 1, do: {a + h * u, f.(a + h * u)}

    Enum.chunk_every([{a, x} | mid] ++ [{a + h, y}], 2, 1, :discard)
    |> Enum.map(fn [{l, p}, {r, q}] -> {l, r, p, q, f} end)
  end
end
