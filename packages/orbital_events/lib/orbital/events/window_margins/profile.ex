defmodule Orbital.Events.WindowMargins.Profile do
  @moduledoc false
  alias Orbital.Foundation.BracketedRoot
  alias Orbital.Events.SampledBoundary

  # Collapse flat runs before testing either side. A constant profile has
  # neither a preferred peak nor a basin boundary.
  def extrema(samples) do
    runs = Enum.chunk_by(samples, &elem(&1, 1))
    triples = Enum.chunk_every([nil | runs] ++ [nil], 3, 1, :discard)

    for [left, [{t, v} | _] = run, right] <- triples, left != nil or right != nil do
      {a, x} = if left, do: List.last(left), else: {t, v}
      {b, y} = if right, do: hd(right), else: List.last(run)

      cond do
        x <= v and v >= y -> {:peak, a, b, t, v}
        x >= v and v <= y -> {:valley, t}
        true -> nil
      end
    end
    |> Enum.reject(&is_nil/1)
  end

  # Safeguarded parabolic interpolation (Brent). The incumbent and two
  # previous estimates define the parabola. Fall back to a golden step
  # when the vertex is outside the bracket or the step is too large.
  def maximum(f, a, b) do
    x = a + (b - a) / 2

    with {:ok, l} <- f.(a),
         {:ok, r} <- f.(b),
         {:ok, m} <- f.(x),
         {:ok, best} <- refine(f, a, b, {x, m}, {a, l}, {b, r}, b - a, 64) do
      {:ok, Enum.max_by([{a, l}, best, {b, r}], &elem(&1, 1))}
    end
  end

  defp refine(f, a, b, {x, y} = best, {w, u} = second, {v, z} = third, last, n) do
    mid = a + (b - a) / 2
    tol = max(1.0e-6, abs(x) * 4.44e-16)

    if n == 0 or max(x - a, b - x) <= 2 * tol do
      {:ok, best}
    else
      p = (x - v) * (y - u)
      q = (x - w) * (y - z)
      d = if p != q, do: ((x - w) * q - (x - v) * p) / (2 * (p - q))

      {step, limit} =
        cond do
          is_number(d) and abs(d) < abs(last) / 2 and x + d > a and x + d < b ->
            safe =
              if min(x + d - a, b - x - d) < 2 * tol,
                do: if(x < mid, do: tol, else: -tol),
                else: d

            {safe, d}

          true ->
            reach = if x < mid, do: b - x, else: a - x
            {0.3819660112501051 * reach, reach}
        end

      t = x + if(step < 0, do: min(step, -tol), else: max(step, tol))

      with {:ok, h} <- f.(t) do
        trial = {t, h}

        if h > y do
          {lo, hi} = if t < x, do: {a, x}, else: {x, b}
          refine(f, lo, hi, trial, best, second, limit, n - 1)
        else
          {lo, hi} = if t < x, do: {t, b}, else: {a, t}

          {next, other} =
            cond do
              h >= u or w == x -> {trial, second}
              h >= z or v == x or v == w -> {second, trial}
              true -> {second, third}
            end

          refine(f, lo, hi, best, next, other, limit, n - 1)
        end
      end
    end
  end

  def interval(f, {t, v}, {a, b}, shift) do
    level = fn x -> with {:ok, y} <- f.(x), do: {:ok, y + shift} end

    with {:ok, l, lc} <- side(level, {t, v + shift}, a),
         {:ok, r, rc} <- side(level, {t, v + shift}, b),
         do: {:ok, {l, r, lc, rc}}
  end

  defp side(f, peak, x) do
    with {:ok, y} <- f.(x) do
      if y >= 0 do
        {:ok, x, true}
      else
        with {:ok, _, _, root, _, _, _} <-
               BracketedRoot.solve(f, peak, {x, y}, %{
                 root_tolerance_s: 1.0e-6,
                 root_max_iterations: 80
               }),
             do: {:ok, root, false}
      end
    end
  end

  def cdf(z), do: 0.5 * :math.erfc(-z / :math.sqrt(2))

  # Invert Q(x) / Q(-z) by bisection in log survival, never 1 - CDF.
  # The Mills expansion avoids erfc underflow in very distant tails.
  defp log_q(x) when x > 26 do
    r = 1 / (x * x)

    -0.5 * x * x - :math.log(x) - 0.9189385332046727 +
      :math.log(1 - r * (1 - r * (3 - r * (15 - 105 * r))))
  end

  defp log_q(x), do: :math.log(cdf(-x))

  def quantile(z, q) do
    target = log_q(-z) + :math.log(1 - q)
    invert(target, max(-z, -10.0), max(-z, 0.0) + 10, 55)
  end

  defp invert(_, a, b, 0), do: (a + b) / 2

  defp invert(target, a, b, n) do
    x = (a + b) / 2
    if log_q(x) > target, do: invert(target, x, b, n - 1), else: invert(target, a, x, n - 1)
  end

  def span(f, %{epoch_s: t, margin: v, sigma: sigma, margin_in_sigmas: z}, {a, b} = basin) do
    shifts = for q <- [0.05, 0.5, 0.95], do: if(sigma == 0, do: 0, else: sigma * quantile(z, q))

    with {:ok, left} <- f.(a),
         {:ok, right} <- f.(b),
         cached = fn
           x when x == a -> {:ok, left}
           x when x == b -> {:ok, right}
           x -> f.(x)
         end,
         {:ok, rows} <-
           SampledBoundary.map(Enum.uniq(shifts), fn shift ->
             with {:ok, {l, r, lc, rc}} <- interval(cached, {t, v}, basin, shift),
                  do: {:ok, {shift, {r - l, lc or rc}}}
           end) do
      by_shift = Map.new(rows)
      [lo, med, hi] = Enum.map(shifts, &elem(Map.fetch!(by_shift, &1), 0))

      {:ok,
       %{
         model: :peak_common_mode,
         p05_s: lo,
         median_s: med,
         p95_s: hi,
         clipped: Enum.any?(rows, fn {_, {_, clipped}} -> clipped end)
       }}
    end
  end
end
