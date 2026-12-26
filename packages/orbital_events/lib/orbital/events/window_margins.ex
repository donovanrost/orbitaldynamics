defmodule Orbital.Events.WindowMargins do
  @moduledoc """
  First-order marginal timing and existence diagnostics for windows and near misses.
  The scalar callback returns a positive margin inside the window, in any
  consistent units. A clipped coverage edge has no physical crossing sigma.
  """
  alias Orbital.Astro.{AccessGeometry, StateCovariance}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Events.EventSearch.Source
  alias Orbital.Foundation.Arguments

  alias Orbital.Events.WindowMargins.{Profile, Validity}
  alias Orbital.Events.SampledBoundary
  alias Orbital.Foundation.Epoch

  def timing_keys,
    do: [
      :interpolation,
      :boundary_refinement,
      :start_boundary,
      :end_boundary,
      :start_boundary_detail,
      :end_boundary_detail,
      :event_timing_policy,
      :event_detector,
      :event_time_tolerance_s,
      :max_sample_step_s,
      :confidence,
      :event_search,
      :window_margins
    ]

  def ground(events, tr, opts, object, site, timeline, samples \\ []) do
    annotate(
      events,
      tr,
      opts,
      fn state ->
        with {:ok, e} <- AccessGeometry.elevation(state, site, timeline),
             do: {:ok, e - object.minimum_elevation_deg}
      end,
      fn ->
        {Enum.map(samples, &{Epoch.to_seconds(&1.state.epoch), &1.elevation_margin_deg}), %{}}
      end,
      ground_gradient(object, site, timeline)
    )
  end

  @doc false
  def ground_gradient(object, site, timeline) do
    fn state ->
      with {:ok, e, grad} <- AccessGeometry.elevation_gradient(state, site, timeline),
           do: {:ok, e - object.minimum_elevation_deg, grad}
    end
  end

  @doc false
  def options(tr, opts) do
    input =
      Keyword.get_lazy(opts, :window_margins, fn ->
        case tr.assumptions[:covariance_solution] do
          {arc, k} when not is_nil(k) -> [covariance: arc, k: k]
          _ -> nil
        end
      end)

    if is_nil(input) do
      {:ok, nil}
    else
      with true <- keys?(input, [:covariance, :k, :near_miss, :validity]),
           %Numerical.Covariance{trajectory: nominal} = arc <- input[:covariance],
           true <-
             nominal.states == tr.states and
               nominal.assumptions[:dense_ephemeris] == tr.assumptions[:dense_ephemeris],
           k = Keyword.get(input, :k, 3),
           true <- positive?(k),
           band = input[:near_miss],
           true <- band?(band),
           {:ok, validity} <- validity(Keyword.get(input, :validity, [])) do
        source = Source.from_trajectory!(tr, interpolation: Source.interpolation(tr))

        {:ok,
         %{
           source: source,
           arc: arc,
           k: k,
           band: band,
           validity: validity,
           lo: Epoch.to_seconds(source.start),
           hi: Epoch.to_seconds(source.stop)
         }}
      else
        _ -> {:error, :invalid_window_margins}
      end
    end
  end

  defp keys?(opts, keys), do: Keyword.keyword?(opts) and Keyword.keys(opts) -- keys == []
  defp positive?(x), do: Arguments.finite_number?(x) and x > 0
  defp band?(nil), do: true
  defp band?({kind, x}) when kind in [:margin, :sigma], do: Arguments.finite_number?(x) and x >= 0
  defp band?(_), do: false
  defp validity(false), do: {:ok, false}

  defp validity(opts) do
    with true <- keys?(opts, [:k, :max_nonlinearity]),
         k = Keyword.get(opts, :k, 2),
         threshold = Keyword.get(opts, :max_nonlinearity, 0.1),
         true <- positive?(k) and positive?(threshold),
         do: {:ok, %{k: k, max_nonlinearity: threshold}}
  end

  def annotate(events, tr, opts, g, scan \\ nil, gradient \\ nil) do
    with {:ok, config} <- options(tr, opts) do
      case config do
        nil ->
          {:ok, events}

        %{band: band} when band != nil and is_nil(scan) ->
          {:error, :unsupported_near_miss}

        _ ->
          {samples, label} = if scan, do: scan.(), else: {[], %{}}
          analyze(events, config, g, samples, label, gradient)
      end
    end
  end

  @doc false
  def analyze(events, config, g, samples, label, gradient \\ nil) do
    f = fn t -> value(config.source, g, t) end
    extrema = Profile.extrema(samples)
    valleys = for {:valley, t} <- extrema, do: t
    peaks = for {:peak, a, b, t, v} <- extrema, do: {a, b, t, v}

    ctx =
      Map.merge(config, %{
        gradient: gradient || fn s -> value_gradient(s, g, 0.001) end,
        g: g,
        f: f,
        valleys: valleys,
        peaks: peaks
      })

    with {:ok, windows} <- SampledBoundary.map(events, &window(&1, ctx)) do
      if ctx.band do
        candidates = for {a, b, _, v} <- peaks, v <= 0, do: {a, b}

        with {:ok, results} <- SampledBoundary.map(candidates, &discover(&1, ctx, events, label)) do
          extra = for {:window, w} <- results, do: w
          misses = for {:miss, m} <- results, do: m

          {:ok,
           %{
             windows: Enum.sort_by(windows ++ Enum.uniq_by(extra, &start/1), &start/1),
             near_misses: Enum.uniq_by(misses, & &1.window_margins.peak.epoch_s)
           }}
        end
      else
        {:ok, windows}
      end
    end
  end

  defp start(w), do: Epoch.to_seconds(w.starts_at)
  defp stop(w), do: Epoch.to_seconds(w.ends_at)

  defp basin(ctx, t) do
    {left, right} = Enum.split_while(ctx.valleys, &(&1 < t))
    {List.last(left, ctx.lo), List.first(right, ctx.hi)}
  end

  defp discover({a, b}, ctx, events, label) do
    with {:ok, {t, v} = point} <- Profile.maximum(ctx.f, a, b) do
      cond do
        Enum.any?(events, &(start(&1) <= t and t <= stop(&1))) ->
          {:ok, nil}

        v > 0 ->
          recover(point, ctx, label)

        true ->
          with {:ok, m} <- diagnostics(ctx, point, basin(ctx, t), [], true) do
            if m, do: {:ok, {:miss, Map.put(label, :window_margins, m)}}, else: {:ok, nil}
          end
      end
    end
  end

  defp recover({t, _} = point, ctx, label) do
    with {:ok, {a, b, lc, rc}} <- Profile.interval(ctx.f, point, basin(ctx, t), 0) do
      metadata =
        Map.merge(label.metadata, %{
          recovered: :sub_cadence,
          start_boundary_detail: %{root_solved: not lc, event_time_tolerance_s: 1.0e-6},
          end_boundary_detail: %{root_solved: not rc, event_time_tolerance_s: 1.0e-6}
        })

      event = %{
        type: label.type,
        starts_at: Epoch.new!(a, ctx.source.start.scale),
        ends_at: Epoch.new!(b, ctx.source.start.scale),
        metadata: metadata
      }

      with {:ok, w} <- window(event, ctx, point), do: {:ok, {:window, w}}
    end
  end

  defp nominal(ctx, a, b) do
    brackets = for {l, r, t, _} <- ctx.peaks, t >= a and t <= b, do: {max(l, a), min(r, b)}
    brackets = if brackets == [], do: [{a, b}], else: brackets

    with {:ok, points} <-
           SampledBoundary.map(brackets, fn {l, r} -> Profile.maximum(ctx.f, l, r) end) do
      [{t, _} = point | rest] = Enum.sort_by(points, fn {x, y} -> {-y, x} end)
      diagnostics(ctx, point, basin(ctx, t), rest, false)
    else
      {:error, :constraint_tie} -> {:ok, unavailable(ctx, %{}, :constraint_tie)}
      e -> e
    end
  end

  defp diagnostics(%{band: {:margin, x}}, {_, v}, _, _, true) when v < -x, do: {:ok, nil}

  defp diagnostics(ctx, {t, v}, bounds, others, miss) do
    base = %{epoch_s: t, margin: v}

    with {:ok, s} <- ctx.source.sampler.(t),
         {:ok, c} <- Numerical.covariance_at(ctx.arc, Epoch.diff(s.epoch, ctx.arc.seed.epoch)),
         {:ok, _, grad} <- ctx.gradient.(s) do
      sigma = StateCovariance.position_sigma(c, grad)
      z = if sigma > 0, do: v / sigma

      tier =
        cond do
          miss -> :near_miss
          v > ctx.k * sigma -> :assured
          true -> :uncertain
        end

      p = if z, do: Profile.cdf(z), else: if(v > 0, do: 1.0, else: 0.0)

      peak =
        Map.merge(base, %{sigma: sigma, margin_in_sigmas: z, tier: tier, existence_probability: p})

      if miss and not inside?(ctx.band, v, sigma) do
        {:ok, nil}
      else
        reason =
          if Enum.any?(others, fn {_, w} -> v - w <= ctx.k * sigma end),
            do: :competing_maxima

        validity = Validity.check(ctx, peak, {c, grad}, bounds, reason)

        with {:ok, span} <-
               if(sigma == 0 and v <= 0, do: {:ok, nil}, else: Profile.span(ctx.f, peak, bounds)) do
          {:ok, %{peak: peak, k: ctx.k, validity: validity, span: span}}
        end
      end
    else
      {:error, r} when r in [:constraint_tie, :undefined_gradient] ->
        if miss and match?({:sigma, _}, ctx.band),
          do: {:ok, nil},
          else: {:ok, unavailable(ctx, base, r)}

      e ->
        e
    end
  end

  defp inside?({:margin, x}, v, _), do: v >= -x
  defp inside?({:sigma, n}, v, s), do: v >= -n * s

  defp unavailable(ctx, base, r),
    do: %{
      k: ctx.k,
      peak: Map.put(base, :status, r),
      span: nil,
      validity: Validity.check(ctx, base, nil, {ctx.lo, ctx.hi}, r)
    }

  defp window(event, %{k: k, lo: lo, hi: hi} = ctx, recovered \\ nil) do
    a = start(event)
    b = stop(event)

    with {:ok, left} <- edge(a, ctx),
         {:ok, right} <- edge(b, ctx),
         {:ok, info} <-
           if(
             recovered &&
               not Enum.any?(ctx.peaks, fn {_, _, t, v} -> t >= a and t <= b and v > 0 end),
             do: diagnostics(ctx, recovered, basin(ctx, elem(recovered, 0)), [], false),
             else: nominal(ctx, a, b)
           ) do
      window = Map.merge(info, %{start: left, end: right})

      margins =
        with x when is_number(x) <- displacement(left, k),
             y when is_number(y) <- displacement(right, k) do
          window
          |> put_interval(:widened, max(lo, a - x), min(hi, b + y))
          |> put_interval(:inner, a + x, b - y)
        else
          _ -> window
        end

      {:ok, %{event | metadata: Map.put(event.metadata, :window_margins, margins)}}
    end
  end

  defp put_interval(window, key, a, b) when a < b,
    do: Map.put(window, key, %{starts_at_s: a, ends_at_s: b})

  defp put_interval(window, _, _, _), do: window
  defp displacement(%{status: :clipped}, _), do: 0
  defp displacement(%{sigma_s: s}, k), do: k * s
  defp displacement(_, _), do: nil

  defp edge(t, %{lo: lo, hi: hi}) when t == lo or t == hi, do: {:ok, %{status: :clipped}}

  defp edge(t, %{source: source, arc: arc, g: g, lo: lo, hi: hi, gradient: gradient}) do
    h = min(0.02, min(t - lo, hi - t) / 2)

    with {:ok, s} <- source.sampler.(t),
         {:ok, center, grad} <- gradient.(s),
         {:ok, c} <- Numerical.covariance_at(arc, Epoch.diff(s.epoch, arc.seed.epoch)),
         {:ok, minus} <- value(source, g, t - h),
         {:ok, plus} <- value(source, g, t + h) do
      sigma = StateCovariance.position_sigma(c, grad)
      rate = (plus - minus) / (2 * h)
      curvature = abs(plus + minus - 2 * center) / (2 * h)

      if abs(rate) <= max(1.0e-15, curvature * 0.01),
        do: {:ok, %{status: :tangent}},
        else: {:ok, %{status: :regular, sigma_s: sigma / abs(rate)}}
    else
      {:error, reason} when reason in [:constraint_tie, :undefined_gradient] ->
        {:ok, %{status: reason}}

      e ->
        e
    end
  end

  @doc "Spatial gradient of a signed boundary scalar in state-frame coordinates, with a two-scale cusp check."
  def position_gradient(s, g, h \\ 0.001) when is_number(h) and h > 0 do
    with {:ok, _, grad} <- value_gradient(s, g, h), do: {:ok, grad}
  end

  @doc false
  def value_gradient(s, g, h) do
    with {:ok, center} <- g.(s),
         {:ok, partials} <-
           Orbital.Events.SampledBoundary.map([0, 1, 2], &partial(s, g, center, &1, h)) do
      {:ok, center, List.to_tuple(partials)}
    end
  end

  defp partial(s, g, center, i, h) do
    r = s.position_km
    at = fn dx -> g.(%{s | position_km: put_elem(r, i, elem(r, i) + dx)}) end

    with {:ok, a} <- at.(-h),
         {:ok, b} <- at.(h),
         {:ok, c} <- at.(-h / 2),
         {:ok, d} <- at.(h / 2) do
      # For a smooth scalar the symmetric second difference shrinks fourfold
      # on halving h. A cusp (e.g. zenith elevation) only shrinks twofold.
      coarse = abs(a + b - 2 * center)
      fine = abs(c + d - 2 * center)
      rounding = 64 * 2.22e-16 * max(1, abs(center))

      if fine > 0.4 * coarse + rounding and (min(a, b) >= center or max(a, b) <= center) do
        {:error, :undefined_gradient}
      else
        {:ok, (d - c) / h}
      end
    end
  end

  defp value(source, g, t) do
    with {:ok, s} <- source.sampler.(t), do: g.(s)
  end
end
