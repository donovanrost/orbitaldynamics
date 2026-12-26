defmodule Orbital.Conjunction.Pc3D do
  @moduledoc """
  Hall's time-integrated expected collision count for independent Gaussian
  equinoctial elements at the supplied epoch. Supply states at nominal TCA.
  A count approximates probability only for an isolated encounter.
  """
  alias Orbital.Conjunction.{Covariance, Pc3DNative}
  alias Orbital.Foundation.Matrix
  @max 8192
  @default_sphere :adaptive
  @model :two_body_equinoctial_gaussian_at_tca

  @doc """
  Evaluate a specified interval in seconds around TCA, even at zero relative speed.
  Select the sphere rule with `sphere: :adaptive` or `sphere: :lebedev_5810`.
  """
  def evaluate(p, cp, s, cs, r, window, opts \\ [])

  def evaluate(p, cp, s, cs, r, {lo, hi} = window, opts)
      when is_number(lo) and is_number(hi) and lo < 0 and hi > 0 do
    with :ok <- Orbital.Conjunction.Encounter.validate_pair(p, s, r) do
      if is_list(opts) and valid?(opts) and Keyword.keys(opts) -- [:sphere] == [] do
        assess(p, cp, s, cs, r, nil, nil, Keyword.put(opts, :window_s, window))
      else
        {:error, :invalid_diagnostic_options}
      end
    end
  end

  def evaluate(_, _, _, _, _, _, _), do: {:error, :invalid_window}

  @doc false
  def valid?(value) when value in [nil, false, true], do: true

  def valid?(opts) do
    Keyword.keyword?(opts) and
      Keyword.keys(opts) -- [:mode, :window_s, :max_evaluations, :long_encounter_s, :sphere] == [] and
      Keyword.get(opts, :sphere, @default_sphere) in [:adaptive, :lebedev_5810] and
      Keyword.get(opts, :mode, :always) in [:always, :triggered] and
      Keyword.get(opts, :max_evaluations, @max) in 1..@max and
      (is_nil(opts[:long_encounter_s]) or
         (is_number(opts[:long_encounter_s]) and opts[:long_encounter_s] > 0)) and
      (is_nil(opts[:window_s]) or
         match?({l, h} when is_number(l) and l < 0 and is_number(h) and h > 0, opts[:window_s]))
  end

  @doc false
  def assess(p, cp, s, cs, r, nominal, v, opts) do
    {result, _} = assess_prepared(p, cp, s, cs, r, nominal, v, opts)
    result
  end

  @doc false
  def assess_prepared(p, cp, s, cs, r, nominal, v, opts) do
    with {:ok, a} <- Covariance.full(cp, p),
         {:ok, b} <- Covariance.full(cs, s),
         {:ok, _} <- Matrix.cholesky(a, 6),
         {:ok, _} <- Matrix.cholesky(b, 6) do
      pa = pack(p, a)
      sb = pack(s, b)
      usage = usage(Pc3DNative.usage(pa, sb, r * 1.0), nominal && nominal.probability)
      evidence = metadata(usage, v, opts)
      prepared = {pa, sb, opts}

      if evidence.trigger == [] do
        {Map.merge(evidence, %{status: :skipped, reason: :not_triggered}), nil}
      else
        result = integrate(prepared, r, nominal, evidence)
        {result, if(result[:evaluated?], do: prepared)}
      end
    else
      {:error, reason} -> {failed_setup(v, opts, reason), nil}
    end
  rescue
    ArithmeticError -> {failed_setup(v, opts, :numerical_range), nil}
  end

  @doc false
  def alternative(prepared, nominal) do
    integrate(prepared, nominal.radius_km, nominal, %{})
  rescue
    ArithmeticError -> unavailable(%{}, :numerical_range)
  end

  defp integrate({pa, sb, opts}, r, nominal, evidence) do
    window = opts[:window_s] || initial(nominal)

    cond do
      r == 0 ->
        unavailable(evidence, :zero_radius)

      is_nil(window) ->
        unavailable(evidence, :coppola_bounds_unavailable)

      true ->
        {l, h} = window

        mode = Keyword.get(opts, :sphere, @default_sphere)

        result =
          Pc3DNative.calculate(
            pa,
            sb,
            r * 1.0,
            {l * 1.0, h * 1.0},
            opts[:window_s] != nil,
            Keyword.get(opts, :max_evaluations, @max),
            %{adaptive: mode == :adaptive, profile: false}
          )

        report(evidence, result, mode)
    end
  end

  defp failed_setup(v, opts, reason) do
    usage =
      Map.merge(usage_parameters(), %{
        basis: :rectilinear,
        status: :unavailable,
        reason: reason,
        level: 0
      })

    unavailable(metadata(usage, v, opts), reason)
  end

  defp metadata(usage, v, opts) do
    trigger =
      if opts[:mode] == :triggered,
        do: triggers(usage, v, opts[:long_encounter_s]),
        else: [:requested]

    %{
      method: :hall_3d_nc,
      model: @model,
      evaluations: 0,
      evaluated?: false,
      trigger: trigger,
      usage: usage,
      variation_skipped?: v[:status] == :skipped
    }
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

  @doc false
  def usage_parameters do
    %{
      extended_cutoff: 0.02,
      offset_cutoff: 0.01,
      inaccurate_cutoff: 0.02,
      proxy_cutoff: 1.0e-10,
      time_sigma_spacing: 1,
      initial_offset_factor: 10,
      time_sigma_diff_limit: 2.5,
      q_diff_limit: 1,
      max_refinements: 20
    }
  end

  @doc false
  def below_proxy?(inaccurate, proxy, nominal) do
    p = usage_parameters()
    inaccurate > p.inaccurate_cutoff and max(proxy, nominal || 0) < p.proxy_cutoff
  end

  defp usage(%{reason: "converged"} = result, nominal) do
    usage_parameters()
    |> Map.merge(Map.take(result, [:level, :extended, :offset, :inaccurate, :log_factor, :proxy]))
    |> Map.merge(%{
      status: :converged,
      basis: :curvilinear,
      below_proxy?: below_proxy?(result.inaccurate, result.proxy, nominal)
    })
  end

  defp usage(result, _) do
    base =
      Map.merge(usage_parameters(), %{
        level: result.level,
        basis: :rectilinear,
        reason: String.to_atom(result.reason)
      })

    if is_number(result.extended) do
      Map.merge(base, %{status: :unconverged, extended: result.extended, offset: result.offset})
    else
      Map.put(base, :status, :unavailable)
    end
  end

  @doc false
  def triggers(i, v, limit) do
    for {name, true} <- [
          variation_exceeded: v[:exceeds_boundary?],
          variation_unavailable: v[:status] == :unavailable,
          usage_unconverged: i.status != :converged,
          extended: is_number(i[:extended]) and i.extended > i.extended_cutoff,
          offset: is_number(i[:offset]) and i.offset > i.offset_cutoff,
          inaccurate:
            i.status == :converged and i.inaccurate > i.inaccurate_cutoff and not i.below_proxy?,
          long_encounter:
            is_number(limit) and is_number(v[:half_width_s]) and v.half_width_s > limit
        ],
        do: name
  end

  defp report(base, res, mode) do
    w = res.work

    sphere = %{
      rule: mode,
      calls: w.calls,
      adaptive_samples: w.accepted,
      accepted_by_rule: Map.take(w, [:band, :meridian, :zero_speed, :cap]),
      fallbacks: Map.take(w, [:density, :velocity, :estimate]),
      mean_nodes: if(w.calls > 0, do: w.total_nodes / w.calls, else: 0.0),
      max_nodes: w.max_nodes,
      tolerance: if(mode == :adaptive and w.calls > 0, do: w.tolerance),
      max_error_estimate: if(w.accepted > 0, do: w.max_error)
    }

    details =
      Map.merge(base, Map.take(res, [:evaluations, :refinements, :pop_iterations, :pop_failures]))
      |> Map.merge(%{evaluated?: true, sphere: sphere, retrograde_reoriented?: res.reoriented})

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
