defmodule Orbital.Conjunction.MaxProbability do
  @moduledoc """
  Maximum circular collision probability under a common standard-deviation scale.
  The projected covariance is regularised once at nominal scale. In whitened
  coordinates the probability is the Gaussian mass of tK, where K is a convex
  ellipse and t is the inverse scale. The perspective cone {(z,t): z ∈ tK}
  is convex. Integrating its indicator times the Gaussian density over z gives
  a log-concave function of t by Prékopa's theorem, hence a unimodal scale curve.
  """
  alias Orbital.Conjunction.Disc

  @doc "Area times peak disc density, maximized over common covariance scales."
  def upper_bound(%{radius_km: r, sigma_km: {sx, sz}, miss_km: {x, z}}) do
    separation = :math.sqrt(x * x + z * z) - r

    if separation > 1.0e-10 * r and sz > 0 and sx > 0 and max(sx, sz) / min(sx, sz) < 1.0e8 do
      # Conservative distance lower bound; divide before squaring.
      ratio = r / separation
      upper = ratio * (max(sx, sz) / min(sx, sz)) * ratio / :math.exp(1)
      if upper > 0 or r == 0, do: min(1.0, upper * (1 + 1.0e-12)), else: nil
    end
  rescue
    ArithmeticError -> nil
  end

  @ratio 0.3819660112501051
  def evaluate(result, opts \\ []) do
    %{radius_km: r, sigma_km: {sx, sz}, miss_km: {x, z}, probability: nominal} = result
    tol = Keyword.get(opts, :tolerance, 0.001)
    bounds = opts[:scale_bounds]
    miss = :math.sqrt(x * x + z * z)
    pc = fn k -> Disc.probability(x, z, k * sx, k * sz, r) end

    with true <- is_number(tol) and tol >= 0 and tol <= 1 and valid_bounds?(bounds),
         {:ok, k, prob, kind} <- optimum(miss, r, x, z, sx, sz, pc) do
      region =
        cond do
          is_nil(k) or abs(k - 1) <= 1.0e-7 -> :at_maximum
          k < 1 -> :dilution
          true -> :robust
        end

      near = prob == 0 or prob - nominal <= tol * prob

      bounded =
        if bounds do
          {lo, hi} = bounds
          scale = min(max(k || lo, lo), hi)
          %{scale: scale, probability: pc.(scale)}
        end

      %{
        scale: k,
        probability: prob,
        kind: kind,
        nominal: nominal,
        region: region,
        diluted?: region == :dilution and not near,
        near_maximum?: near,
        bounded: bounded,
        tolerance: tol
      }
    else
      false -> %{status: :unavailable, reason: :invalid_max_probability_options}
      {:error, reason} -> %{status: :unavailable, reason: reason}
    end
  rescue
    ArithmeticError -> %{status: :unavailable, reason: :numerical_range}
  end

  defp valid_bounds?(nil), do: true
  defp valid_bounds?({lo, hi}), do: is_number(lo) and is_number(hi) and lo > 0 and lo <= hi
  defp valid_bounds?(_), do: false
  defp optimum(_, r, _, _, _, _, _) when r == 0, do: {:ok, nil, 0.0, :zero}

  defp optimum(d, r, _, _, _, _, _) when d <= r,
    do: {:ok, 0.0, if(d == r, do: 0.5, else: 1.0), :limit_zero_scale}

  defp optimum(d, r, x, z, sx, sz, pc) do
    # The log-scale derivative of each density changes sign at its whitened
    # distance divided by sqrt(2). Bound those distances over the whole disc.
    root = :math.sqrt(2)
    seed = :math.sqrt((x / sx) ** 2 + (z / sz) ** 2) / root
    lo = :math.log((d - r) / (sx * root))
    hi = :math.log(seed + r / (sz * root))
    f = fn u -> pc.(:math.exp(u)) end
    start = :math.log(seed)
    value = f.(start)
    search(f, lo, hi, {start, value}, {start, value}, {start, value}, 0.0, 100)
  end

  # Brent's bounded parabolic search with a golden-section safeguard.
  defp search(_, _, _, _, _, _, _, 0), do: {:error, :evaluation_budget_exhausted}

  defp search(f, a, b, {x, fx} = best, {w, fw} = second, {v, fv} = third, step, left) do
    mid = (a + b) / 2
    tol = 5.0e-9

    if abs(x - mid) + (b - a) / 2 <= 2 * tol do
      {:ok, :math.exp(x), fx, :attained}
    else
      r = (x - w) * (fx - fv)
      q = (x - v) * (fx - fw)
      p = (x - v) * q - (x - w) * r
      den = 2 * (q - r)
      parabola = if den != 0, do: -p / den

      {delta, span} =
        if parabola && abs(parabola) < abs(step) / 2 &&
             x + parabola > a + tol && x + parabola < b - tol do
          {parabola, parabola}
        else
          span = if x < mid, do: b - x, else: a - x
          {@ratio * span, span}
        end

      u = x + if(abs(delta) >= tol, do: delta, else: if(delta >= 0, do: tol, else: -tol))
      trial = {u, fu} = {u, f.(u)}

      {a, b, best, second, third} =
        cond do
          fu >= fx ->
            {if(u < x, do: a, else: x), if(u < x, do: x, else: b), trial, best, second}

          true ->
            {s, t} =
              cond do
                fu >= fw or w == x -> {trial, second}
                fu >= fv or v == x or v == w -> {second, trial}
                true -> {second, third}
              end

            {if(u < x, do: u, else: a), if(u < x, do: b, else: u), best, s, t}
        end

      search(f, a, b, best, second, third, span, left - 1)
    end
  end
end
