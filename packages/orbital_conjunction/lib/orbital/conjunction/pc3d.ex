defmodule Orbital.Conjunction.Pc3D do
  @moduledoc """
  Hall's time-integrated expected collision count for independent Gaussian
  equinoctial elements at the supplied epoch. Supply states at nominal TCA.
  A count approximates probability only for an isolated encounter.
  """
  alias Orbital.Conjunction.{Covariance, OffsetVariation, Pc3DNative}
  alias Orbital.Foundation.{Matrix, Vector3}
  @max 8192
  @model :two_body_equinoctial_gaussian_at_tca

  @doc "Evaluate a specified interval in seconds around TCA, even at zero relative speed."
  def evaluate(p, cp, s, cs, r, {lo, hi} = window)
      when is_number(lo) and is_number(hi) and lo < 0 and hi > 0 do
    with :ok <- Orbital.Conjunction.Encounter.validate_pair(p, s, r) do
      assess(p, cp, s, cs, r, nil, nil, window_s: window)
    end
  end

  def evaluate(_, _, _, _, _, _), do: {:error, :invalid_window}

  @doc false
  def valid?(value) when value in [nil, false, true], do: true

  def valid?(opts) do
    Keyword.keyword?(opts) and
      Keyword.keys(opts) -- [:mode, :window_s, :max_evaluations, :long_encounter_s] == [] and
      Keyword.get(opts, :mode, :always) in [:always, :triggered] and
      Keyword.get(opts, :max_evaluations, @max) in 1..@max and
      (is_nil(opts[:long_encounter_s]) or
         (is_number(opts[:long_encounter_s]) and opts[:long_encounter_s] > 0)) and
      (is_nil(opts[:window_s]) or
         match?({l, h} when is_number(l) and l < 0 and is_number(h) and h > 0, opts[:window_s]))
  end

  @doc false
  def assess(p, cp, s, cs, r, nominal, v, opts) do
    base = metadata(v, opts)

    with {:ok, a} <- Covariance.full(cp, p),
         {:ok, b} <- Covariance.full(cs, s),
         {:ok, _} <- Matrix.cholesky(a, 6),
         {:ok, _} <- Matrix.cholesky(b, 6) do
      indicators = indicators(p, a, s, b)

      trigger =
        if opts[:mode] == :triggered,
          do: triggers(indicators, v, opts[:long_encounter_s]),
          else: [:requested]

      evidence = Map.merge(base, %{initial_rectilinear: indicators, trigger: trigger})

      cond do
        trigger == [] ->
          Map.merge(evidence, %{status: :skipped, reason: :not_triggered})

        r == 0 ->
          unavailable(evidence, :zero_radius)

        true ->
          window = opts[:window_s] || initial(nominal)

          case window do
            {l, h} ->
              result =
                Pc3DNative.calculate(
                  pack(p, a),
                  pack(s, b),
                  r * 1.0,
                  {l * 1.0, h * 1.0},
                  opts[:window_s] != nil,
                  Keyword.get(opts, :max_evaluations, @max),
                  nil
                )

              report(evidence, result)

            _ ->
              unavailable(evidence, :coppola_bounds_unavailable)
          end
      end
    else
      {:error, reason} -> unavailable(base, reason)
    end
  rescue
    ArithmeticError ->
      unavailable(metadata(v, opts), :numerical_range)
  end

  defp metadata(v, opts) do
    base = %{
      method: :hall_3d_nc,
      model: @model,
      evaluations: 0,
      trigger: [:requested],
      variation_skipped?: v[:status] == :skipped
    }

    if opts[:mode] == :triggered and v[:reason] == :below_pc_floor,
      do: Map.put(base, :incomplete_trigger, :variation_pc_floor),
      else: base
  end

  defp initial(%{coppola_bounds_s: {l, h}, linear_tca_offset_s: t}), do: {l + t, h + t}
  defp initial(_), do: nil
  defp unavailable(base, why), do: Map.merge(base, %{status: :unavailable, reason: why})

  defp pack(x, c),
    do:
      Enum.map(
        Tuple.to_list(x.position_km) ++ Tuple.to_list(x.velocity_km_s) ++ List.flatten(c),
        &(&1 * 1.0)
      )

  # CARA UsageViolationPc2D, initial rectilinear indicators, gamma = 1e-16.
  defp indicators(p, a, s, b) do
    pos = fn c -> Enum.map(Enum.take(c, 3), &Enum.take(&1, 3)) end

    with {:ok, l} <- Matrix.cholesky(Enum.zip_with(pos.(a), pos.(b), &Matrix.plus/2), 3),
         t1 when is_number(t1) <- OffsetVariation.period(p),
         t2 when is_number(t2) <- OffsetVariation.period(s),
         v = Matrix.forward(l, Tuple.to_list(Vector3.subtract(p.velocity_km_s, s.velocity_km_s))),
         q when q > 0 <- Matrix.dot(v, v) do
      r = Matrix.forward(l, Tuple.to_list(Vector3.subtract(p.position_km, s.position_km)))
      t = -Matrix.dot(r, v) / q
      half = 8.304785425194114 / :math.sqrt(q)
      period = min(t1, t2)

      %{
        extended: min(1.0, 2 * half / period),
        offset: min(1.0, (abs(t) + half) / period),
        extended_cutoff: 0.02,
        offset_cutoff: 0.01
      }
    else
      _ -> nil
    end
  end

  @doc false
  def triggers(i, v, limit) do
    for {name, true} <- [
          variation_exceeded: v[:exceeds_boundary?],
          variation_unavailable: v[:status] == :unavailable,
          indicators_unavailable: is_nil(i),
          extended: i && i.extended > i.extended_cutoff,
          offset: i && i.offset > i.offset_cutoff,
          long_encounter:
            is_number(limit) and is_number(v[:half_width_s]) and v.half_width_s > limit
        ],
        do: name
  end

  defp report(base, res) do
    details =
      Map.merge(base, Map.take(res, [:evaluations, :refinements, :pop_iterations, :pop_failures]))
      |> Map.merge(%{lebedev_points: 5810, retrograde_reoriented?: res.reoriented})

    case res.reason do
      "below_numerical_range" ->
        Map.merge(details, %{
          status: :converged,
          reason: :below_numerical_range,
          nc: 0.0,
          segment_s: res.segment_s,
          peaks: 0,
          edge?: false,
          review?: false
        })

      "converged" ->
        {l, h} = res.duration_s
        {a, b} = res.segment_s
        extended = (h - l) / (b - a)
        offset = max(l / a, h / b)
        sharp = res.average_nodes < 0.99 * 58.1 and res.nc >= 1.0e-15

        Map.merge(details, %{
          status: :converged,
          nc: res.nc,
          segment_s: res.segment_s,
          duration_s: res.duration_s,
          t_peak_s: res.t_peak_s,
          peaks: res.peaks,
          edge?: res.edge,
          extended: extended,
          offset: offset,
          average_nodes: res.average_nodes,
          sharp_integrand?: sharp,
          review?:
            res.edge or res.peaks != 1 or extended > 0.5 or offset > 0.75 or sharp or res.nc > 1
        })

      reason ->
        status =
          if reason in ~w(pop_failed no_resolved_flux evaluation_budget_exhausted time_resolution),
            do: :unconverged,
            else: :unavailable

        Map.merge(details, %{status: status, reason: String.to_atom(reason)})
    end
  end
end
