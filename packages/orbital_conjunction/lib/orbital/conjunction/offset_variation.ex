defmodule Orbital.Conjunction.OffsetVariation do
  @moduledoc """
  Hall's offset-from-TCA variation for two-body motion with an analytic Cartesian
  state transition matrix. Sampling projects the propagated position covariance and
  the instantaneous miss into the local encounter plane. Full covariance
  defects accompany the unremediated curve.
  """
  alias Orbital.Astro.LocalOrbitalFrame
  alias Orbital.Conjunction.{Covariance, Encounter, Kepler}
  alias Orbital.Foundation.{CentralBody, Matrix, Vector3}

  def evaluate(nominal, p, cp, s, cs, opts) do
    boundary = Keyword.get(opts, :boundary, 0.8)
    cap = Keyword.get(opts, :max_evaluations, 513)

    evidence = %{
      boundary: boundary,
      nominal: nominal.probability,
      bounds_s: nominal.coppola_bounds_s
    }

    with true <- is_number(boundary) and boundary >= 0 and is_integer(cap) and cap > 0,
         {:ok, a} <- covariance(cp, p),
         {:ok, b} <- covariance(cs, s),
         {lo, hi} <- nominal.coppola_bounds_s do
      half = max(hi - lo, max(abs(lo), abs(hi)))

      npd = %{
        primary: not match?({:ok, _}, Matrix.cholesky(a, 6)),
        secondary: not match?({:ok, _}, Matrix.cholesky(b, 6))
      }

      period = Enum.min(Enum.reject([period(p), period(s)], &is_nil/1), fn -> nil end)
      fraction = if period, do: half / period

      evidence =
        Map.merge(evidence, %{
          covariance_npd: npd,
          scope: :unremediated_only,
          half_width_s: half,
          half_width_over_period: fraction
        })

      segments =
        max(if(fraction && fraction > 0.01, do: 16, else: 8), 2 * ceil(32 * (fraction || 0)))

      with false <- nominal.remediated?,
           :ok <- budget(segments + 1, cap) do
        primary = Kepler.prepare(p, a)
        secondary = Kepler.prepare(s, b)

        sample = fn t ->
          with {:ok, {pt, {:inertial, pc}}} <- Kepler.at(primary, t),
               {:ok, {st, {:inertial, sc}}} <- Kepler.at(secondary, t),
               {:ok, result} <-
                 Encounter.project(
                   Vector3.subtract(pt.position_km, st.position_km),
                   Vector3.subtract(pt.velocity_km_s, st.velocity_km_s),
                   Covariance.add(pc, sc),
                   nominal.radius_km,
                   :reject
                 ) do
            {:ok, Encounter.probability(result)}
          end
        end

        case extrema(sample, half, segments, cap, nominal.probability) do
          {:ok, {tmin, pmin}, {tmax, pmax}, count} ->
            midpoint = nominal.probability / 2 + pmin / 2

            values =
              Map.merge(evidence, %{
                minimum: pmin,
                maximum: pmax,
                midpoint: midpoint,
                t_minimum_s: tmin,
                t_maximum_s: tmax,
                evaluations: count
              })

            if midpoint > 0 do
              v = :math.log10(pmax) - :math.log10(midpoint)
              Map.merge(values, %{status: :converged, metric: v, exceeds_boundary?: v > boundary})
            else
              unavailable(values, if(pmax == 0, do: :all_underflow, else: :midpoint_underflow))
            end

          {:error, reason} ->
            unavailable(evidence, reason)
        end
      else
        true -> unavailable(evidence, :projected_covariance_requires_remediation)
        {:error, r} -> unavailable(evidence, r)
      end
    else
      false -> unavailable(evidence, :invalid_variation_options)
      :unavailable -> unavailable(evidence, :coppola_bounds_unavailable)
      {:error, r} -> unavailable(evidence, r)
    end
  rescue
    ArithmeticError -> %{status: :unavailable, reason: :numerical_range}
  end

  defp unavailable(map, reason), do: Map.merge(map, %{status: :unavailable, reason: reason})
  defp budget(n, nmax) when n <= nmax, do: :ok
  defp budget(_, _), do: {:error, :evaluation_budget_exhausted}

  defp covariance({axes, rows}, state) do
    rows = Enum.map(list(rows), &list/1)

    cond do
      length(rows) == 3 ->
        {:error, :velocity_covariance_required}

      not Matrix.shape?(rows, 6, 6) or rows != Matrix.transpose(rows) ->
        {:error, :invalid_covariance}

      axes == :inertial ->
        {:ok, rows}

      true ->
        with {:ok, %{matrix: rotation}} <- LocalOrbitalFrame.prepare(state, :rtn, :inertial) do
          q = rotation |> Tuple.to_list() |> Enum.map(&Tuple.to_list/1) |> Matrix.transpose()
          zeros = [0, 0, 0]
          rot = Enum.map(q, &(&1 ++ zeros)) ++ Enum.map(q, &(zeros ++ &1))
          {:ok, Matrix.sandwich(rot, rows)}
        end
    end
  end

  defp list(x) when is_tuple(x), do: Tuple.to_list(x)
  defp list(x) when is_list(x), do: x
  defp list(_), do: []

  defp period(s) do
    mu = CentralBody.earth().mu_km3_s2
    inv = 2 / Vector3.norm(s.position_km) - Vector3.dot(s.velocity_km_s, s.velocity_km_s) / mu
    if inv > 0, do: 2 * :math.pi() / :math.sqrt(mu * inv ** 3)
  end

  defp extrema(f, width, n, cap, p0) do
    times = for i <- -div(n, 2)..div(n, 2), do: width * (2 * i / n)

    with {:ok, grid} <- samples(f, times, %{0.0 => p0}, cap) do
      brackets =
        for [a, b, c] <- Enum.chunk_every(times, 3, 1, :discard),
            ((grid[b] >= grid[a] and grid[b] >= grid[c]) or
               (grid[b] <= grid[a] and grid[b] <= grid[c])) and
              (grid[b] != grid[a] or grid[b] != grid[c]),
            do: {a, b, c, grid[b] >= grid[a] and grid[b] >= grid[c]}

      Enum.reduce_while(brackets, {:ok, grid}, fn bracket, {:ok, cache} ->
        case refine(f, bracket, cache, cap, 0) do
          {:ok, _} = ok -> {:cont, ok}
          error -> {:halt, error}
        end
      end)
      |> case do
        {:ok, cache} ->
          {:ok, Enum.min_by(cache, &elem(&1, 1)), Enum.max_by(cache, &elem(&1, 1)),
           map_size(cache)}

        error ->
          error
      end
    end
  end

  defp samples(f, times, cache, cap) do
    Enum.reduce_while(times, {:ok, cache}, fn t, {:ok, m} ->
      cond do
        Map.has_key?(m, t) ->
          {:cont, {:ok, m}}

        map_size(m) >= cap ->
          {:halt, {:error, :evaluation_budget_exhausted}}

        true ->
          case f.(t) do
            {:ok, p} -> {:cont, {:ok, Map.put(m, t, p)}}
            {:error, r} -> {:halt, {:error, r}}
          end
      end
    end)
  end

  defp refine(f, {a, b, c, maximize}, cache, cap, iteration) do
    left = (a + b) / 2
    right = (b + c) / 2

    with {:ok, m} <- samples(f, [left, right], cache, cap) do
      best = if(maximize, do: &Enum.max_by/2, else: &Enum.min_by/2).([b, left, right], &m[&1])

      {lo, mid, hi} =
        cond do
          best == left -> {a, left, b}
          best == right -> {b, right, c}
          true -> {left, b, right}
        end

      value = m[mid]

      if (iteration >= 1 and max(abs(m[lo] - value), abs(m[hi] - value)) <= 1.0e-5 * value) or
           (left in [a, b] and right in [b, c]) do
        # Once both neighboring samples resolve the peak, interpolate its vertex.
        # Bisection first prevents near-zero tails from masquerading as a flat peak.
        dl = if value > 0, do: (value - m[lo]) / value, else: 0
        dr = if value > 0, do: (value - m[hi]) / value, else: 0
        l = mid - lo
        r = hi - mid
        den = r * dl + l * dr
        t = if den != 0, do: mid + (r * r * dl - l * l * dr) / (2 * den), else: mid
        samples(f, [min(max(t, lo), hi)], m, cap)
      else
        refine(f, {lo, mid, hi, maximize}, m, cap, iteration + 1)
      end
    end
  end
end
