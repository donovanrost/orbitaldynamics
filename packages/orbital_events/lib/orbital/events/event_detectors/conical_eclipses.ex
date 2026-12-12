defmodule Orbital.Events.EventDetectors.ConicalEclipses do
  @moduledoc false
  alias Orbital.Astro.Environment.{SolarGeometry, Shadow}
  alias Orbital.Events.{BoundaryRoot, SampledBoundary}
  alias Orbital.Foundation.{CentralBody, Frame}

  @model :finite_sun_spherical_occultation
  def detect(%{states: []}, _), do: {:ok, []}

  def detect(tr, opts) do
    [first | _] = tr.states
    body = Keyword.get(opts, :central_body, CentralBody.earth())

    with {:ok, p} <-
           SolarGeometry.prepare(
             opts,
             body,
             first,
             List.last(tr.states).epoch.seconds_since_j2000
           ),
         {:ok, controls} when is_map(controls) <-
           BoundaryRoot.options(opts, :linear_sample_crossing),
         {:ok, samples} <-
           SampledBoundary.map(tr.states, fn state ->
             if Frame.compatible?(first.frame, state.frame) and
                  first.epoch.scale == state.epoch.scale do
               with {:ok, margins} <- margins(p, state), do: {:ok, {state, margins}}
             else
               {:error, :incompatible_eclipse_states}
             end
           end),
         {:ok, windows} <- windows(samples, p, tr.assumptions[:dense_ephemeris], controls) do
      {:ok, products(windows, p, tr)}
    else
      {:ok, :linear} -> {:error, :conical_eclipse_requires_bracketed_root}
      error -> error
    end
  end

  defp margins(p, state) do
    with {:ok, sun, bodies} <- SolarGeometry.positions(p, state.epoch.seconds_since_j2000, nil),
         {:ok, values} <-
           SampledBoundary.map(bodies, &Shadow.contact_margins(state.position_km, sun, &1)),
         do: {:ok, List.to_tuple(values)}
  end

  defp windows(samples, p, dense, controls) do
    keys =
      for {body, i} <- Enum.with_index(if(p.moon, do: [:earth, :moon], else: [:earth])),
          {kind, j} <- Enum.with_index([:any_obscuration, :umbra, :antumbra]),
          do: {body, kind, i, j}

    SampledBoundary.map(keys, fn {body, kind, i, j} ->
      get = fn values -> elem(elem(values, i), j) end
      at = fn state -> with {:ok, values} <- margins(p, state), do: {:ok, get.(values)} end

      with {:ok, refined} <- interior_samples(samples, i, j, dense, p) do
        scan(refined, get, at, body, kind, dense, controls)
      end
    end)
  end

  # Nested contacts can lie between two penumbral samples. For outer contacts
  # examine both brackets adjacent to a sampled local minimum.
  defp interior_samples([first | _] = samples, i, j, dense, p) do
    margin = fn {_, values}, index -> elem(elem(values, i), index) end
    padded = [nil | samples] ++ [nil]

    Enum.reduce_while(Enum.chunk_every(padded, 4, 1, :discard), {:ok, [first]}, fn [
                                                                                     prev,
                                                                                     a,
                                                                                     b,
                                                                                     following
                                                                                   ],
                                                                                   {:ok, acc} ->
      ga = margin.(a, j)
      gb = margin.(b, j)

      outer =
        if j == 0 do
          (prev && ga <= margin.(prev, 0) && ga <= gb) ||
            (following && gb <= margin.(following, 0) && gb <= ga)
        else
          min(margin.(a, 0), margin.(b, 0)) <= 0 and
            max(margin.(a, 3 - j), margin.(b, 3 - j)) > 0
        end

      if ga > 0 and gb > 0 and outer do
        {left, _} = a
        {right, _} = b

        at = fn t ->
          with {:ok, state} <- BoundaryRoot.state_at(left, right, dense, t),
               {:ok, v} <- margins(p, state),
               do: {:ok, {elem(elem(v, i), j), {state, v}}}
        end

        case minimum(at, left.epoch.seconds_since_j2000, right.epoch.seconds_since_j2000) do
          {:ok, {g, sample}} when g < 0 -> {:cont, {:ok, [b, sample | acc]}}
          {:ok, _} -> {:cont, {:ok, [b | acc]}}
          error -> {:halt, error}
        end
      else
        {:cont, {:ok, [b | acc]}}
      end
    end)
    |> case do
      {:ok, rev} -> {:ok, Enum.reverse(rev)}
      error -> error
    end
  end

  @golden 0.6180339887498949
  defp minimum(at, a, b) do
    x = b - @golden * (b - a)
    y = a + @golden * (b - a)
    with {:ok, l} <- at.(x), {:ok, r} <- at.(y), do: minimum(at, a, b, x, y, l, r, 32)
  end

  defp minimum(_, _, _, _, _, l, r, 0), do: {:ok, min(l, r)}
  defp minimum(_, _, _, _, _, {g, _} = l, _, _) when g < 0, do: {:ok, l}
  defp minimum(_, _, _, _, _, _, {g, _} = r, _) when g < 0, do: {:ok, r}

  defp minimum(at, a, b, x, y, l, r, n) do
    if elem(l, 0) < elem(r, 0) do
      z = y - @golden * (y - a)
      with {:ok, v} <- at.(z), do: minimum(at, a, y, z, x, v, l, n - 1)
    else
      z = x + @golden * (b - x)
      with {:ok, v} <- at.(z), do: minimum(at, x, b, y, z, r, v, n - 1)
    end
  end

  defp scan(samples, get, at, body, kind, dense, controls) do
    [{initial, values} | _] = samples
    start = if get.(values) <= 0, do: clipped(initial, :clipped_start)

    result =
      Enum.chunk_every(samples, 2, 1, :discard)
      |> Enum.reduce_while({start, []}, fn [{a, ga}, {b, gb}], {start, done} ->
        left = get.(ga)
        right = get.(gb)

        if left <= 0 == right <= 0 do
          {:cont, {start, done}}
        else
          case BoundaryRoot.solve(a, b, left, right, dense, at, @model, controls) do
            {:ok, root} ->
              edge = {root.epoch, root.assumptions}

              if right <= 0,
                do: {:cont, {edge, done}},
                else: {:cont, {nil, [window(body, kind, start, edge) | done]}}

            error ->
              {:halt, error}
          end
        end
      end)

    case result do
      {:error, _} = e ->
        e

      {nil, done} ->
        {:ok, Enum.reverse(done)}

      {start, done} ->
        {last, _} = List.last(samples)
        {:ok, Enum.reverse([window(body, kind, start, clipped(last, :clipped_end)) | done])}
    end
  end

  defp clipped(state, label), do: {state.epoch, %{boundary: label, root_solved: false}}

  defp window(body, kind, {a, ad}, {b, bd}),
    do: %{
      occulter: body,
      regime: kind,
      starts_at_s: a.seconds_since_j2000,
      ends_at_s: b.seconds_since_j2000,
      start_boundary_detail: ad,
      end_boundary_detail: bd
    }

  defp union(windows) do
    windows
    |> Enum.sort_by(& &1.starts_at_s)
    |> Enum.reduce([], fn w, acc ->
      case acc do
        [{lo, hi} | rest] when w.starts_at_s <= hi -> [{lo, max(hi, w.ends_at_s)} | rest]
        _ -> [{w.starts_at_s, w.ends_at_s} | acc]
      end
    end)
    |> Enum.reverse()
  end

  defp products(groups, p, tr) do
    windows = List.flatten(groups)

    limits =
      [:spherical_occulters, :uniform_solar_disc, :sample_cadence_limited, :geometric_positions] ++
        if(p.moon, do: [], else: [:lunar_occultation_not_modelled])

    binding = SolarGeometry.binding(p)
    outer = Enum.filter(windows, &(&1.regime == :any_obscuration))
    umbra = windows |> Enum.filter(&(&1.regime == :umbra)) |> union()
    times = Enum.map(tr.states, & &1.epoch.seconds_since_j2000)

    gap =
      times
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map(fn [a, b] -> b - a end)
      |> Enum.max(fn -> 0.0 end)

    for {a, b} <- union(outer) do
      contacts = Enum.filter(windows, &(&1.ends_at_s >= a and &1.starts_at_s <= b))
      first = Enum.find(outer, &(&1.starts_at_s == a))
      last = Enum.find(outer, &(&1.ends_at_s == b))
      edges = [first.start_boundary_detail, last.end_boundary_detail]
      roots = Enum.count(edges, & &1.root_solved)
      epoch = hd(tr.states).epoch

      %{
        type: :eclipse,
        starts_at: %{epoch | seconds_since_j2000: a},
        ends_at: %{epoch | seconds_since_j2000: b},
        metadata: %{
          scenario_id: tr.scenario_id,
          shadow_model: @model,
          central_body: :earth,
          central_body_radius_km: p.earth_radius_km,
          occulters: binding.occulters,
          solar_geometry: binding,
          contacts: contacts,
          any_obscuration_duration_s: b - a,
          umbra_duration_s:
            Enum.reduce(umbra, 0.0, fn {x, y}, sum -> sum + max(0.0, min(y, b) - max(x, a)) end),
          sample_count: Enum.count(times, &(&1 >= a and &1 <= b)),
          known_limits: limits,
          interpolation: BoundaryRoot.interpolation(tr.assumptions[:dense_ephemeris]),
          boundary_refinement: :conical_contact_bracketed_root,
          start_boundary_detail: first.start_boundary_detail,
          end_boundary_detail: last.end_boundary_detail,
          event_timing_policy: :sampled_state_bracketed_root_refinement,
          event_detector: :eclipses,
          root_refined_boundary_count: roots,
          clipped_boundary_count: 2 - roots,
          confidence:
            Enum.at(
              [
                :sampled_clipped_no_root,
                :mixed_root_refined_and_sample_clipped,
                :bounded_root_in_interpolated_state
              ],
              roots
            ),
          max_sample_step_s: gap,
          event_time_tolerance_s:
            max(
              Map.get(first.start_boundary_detail, :event_time_tolerance_s, gap),
              Map.get(last.end_boundary_detail, :event_time_tolerance_s, gap)
            )
        }
      }
    end
  end
end
