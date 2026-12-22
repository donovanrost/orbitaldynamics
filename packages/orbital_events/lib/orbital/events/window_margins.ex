defmodule Orbital.Events.WindowMargins do
  @moduledoc """
  First-order marginal timing and existence diagnostics for nominal windows.
  The scalar callback returns a positive margin inside the window, in any
  consistent units. A clipped coverage edge has no physical crossing sigma.
  """
  alias Orbital.Astro.{AccessGeometry, StateCovariance}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Events.EventSearch.Source
  alias Orbital.Foundation.Arguments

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

  def ground(events, tr, opts, object, site, timeline) do
    annotate(events, tr, opts, fn state ->
      with {:ok, e} <- AccessGeometry.elevation(state, site, timeline),
           do: {:ok, e - object.minimum_elevation_deg}
    end)
  end

  def annotate(events, tr, opts, margin) do
    case Keyword.get_lazy(opts, :window_margins, fn ->
           case tr.assumptions[:covariance_solution] do
             {_, nil} -> nil
             binding -> binding
           end
         end) do
      nil ->
        {:ok, events}

      {%Numerical.Covariance{trajectory: nominal} = arc, k} ->
        if Arguments.finite_number?(k) and k > 0 and nominal.states == tr.states do
          source = Source.from_trajectory!(tr, interpolation: Source.interpolation(tr))
          Orbital.Events.SampledBoundary.map(events, &window(&1, source, arc, k, margin))
        else
          {:error, :invalid_window_margins}
        end

      _ ->
        {:error, :invalid_window_margins}
    end
  end

  defp window(event, source, arc, k, g) do
    a = Orbital.Foundation.Epoch.to_seconds(event.starts_at)
    b = Orbital.Foundation.Epoch.to_seconds(event.ends_at)
    lo = Orbital.Foundation.Epoch.to_seconds(source.start)
    hi = Orbital.Foundation.Epoch.to_seconds(source.stop)

    with {:ok, left} <- edge(a, source, arc, g, lo, hi),
         {:ok, right} <- edge(b, source, arc, g, lo, hi),
         {:ok, peak} <- peak(source, arc, g, a, b, k) do
      window = %{k: k, start: left, end: right, peak: peak}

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

  defp edge(t, _, _, _, lo, hi) when t == lo or t == hi, do: {:ok, %{status: :clipped}}

  defp edge(t, source, arc, g, lo, hi) do
    h = min(0.02, min(t - lo, hi - t) / 2)

    with {:ok, s} <- source.sampler.(t),
         {:ok, sigma} <- projected(s, arc, g),
         {:ok, minus} <- value(source, g, t - h),
         {:ok, plus} <- value(source, g, t + h),
         {:ok, center} <- g.(s) do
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

  defp projected(s, arc, g) do
    with {:ok, c} <-
           Numerical.covariance_at(
             arc,
             Orbital.Foundation.Epoch.diff(s.epoch, arc.seed.epoch)
           ),
         {:ok, gradient} <- position_gradient(s, g) do
      {:ok, StateCovariance.position_sigma(c, gradient)}
    end
  end

  @doc "Spatial gradient of a signed boundary scalar in state-frame coordinates, with a two-scale cusp check."
  def position_gradient(s, g, h \\ 0.001) when is_number(h) and h > 0 do
    with {:ok, center} <- g.(s),
         {:ok, partials} <-
           Orbital.Events.SampledBoundary.map([0, 1, 2], &partial(s, g, center, &1, h)) do
      {:ok, List.to_tuple(partials)}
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

  defp peak(source, arc, g, a, b, k) do
    at = fn t ->
      with {:ok, v} <- value(source, g, t), do: {:ok, {-v, t}}
    end

    with {:ok, interior} <- Orbital.Foundation.BracketedRoot.interior_minimum(at, a, b, :refine),
         {:ok, left} <- at.(a),
         {:ok, right} <- at.(b),
         {_, t} = Enum.min([interior, left, right]),
         {:ok, s} <- source.sampler.(t),
         {:ok, v} <- g.(s),
         {:ok, sigma} <- projected(s, arc, g) do
      {:ok,
       %{
         epoch_s: t,
         margin: v,
         sigma: sigma,
         margin_in_sigmas: if(sigma > 0, do: v / sigma),
         existence_uncertain: v <= k * sigma
       }}
    else
      {:error, reason} when reason in [:constraint_tie, :undefined_gradient] ->
        {:ok, %{status: reason}}

      e ->
        e
    end
  end
end
