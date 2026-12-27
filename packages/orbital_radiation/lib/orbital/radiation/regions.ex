defmodule Orbital.Radiation.Regions do
  @moduledoc """
  Environment quantities and high-flux windows. Search brackets bound transitions,
  including jumps on the scaled map grid. A scan may miss short excursions.
  Peak refinement is a local estimate around the largest observed value.
  """
  alias Orbital.Events.EventSearch
  alias Orbital.Events.EventSearch.{Function, Source}
  alias Orbital.Events.EventDetectors.Thresholds
  alias Orbital.Astro.EarthOrientation.{Parameters, Series, Timeline}
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Radiation.{Spectrum, TrappedFlux}

  def quantity(model, kind, opts \\ []) do
    opts = Keyword.validate!(opts, [:earth_orientation, :energy_mev])
    policy = opts[:earth_orientation]

    {units, grid} =
      case kind do
        :b_nt -> {"nT", []}
        :l -> {"RE", []}
        :integral -> {"cm^-2 s^-1", [Keyword.fetch!(opts, :energy_mev)]}
        :differential -> {"cm^-2 s^-1 MeV^-1", [Keyword.fetch!(opts, :energy_mev)]}
      end

    if grid != [], do: TrappedFlux.flux(model, [], grid)

    batch = fn states ->
      pts = TrappedFlux.positions!(states, policy)

      s =
        if grid == [],
          do: TrappedFlux.magnetic_coordinates(model, pts),
          else: TrappedFlux.flux(model, pts, grid)

      {:ok, Enum.with_index(states, fn _, i -> reading(s, i, kind) end)}
    end

    scalar = fn state ->
      {:ok, [result]} = batch.([state])
      result
    end

    assumptions =
      Map.merge(model.provenance, %{"quantity" => Atom.to_string(kind), "energies_mev" => grid})

    f =
      Function.new!("radiation.#{kind}", scalar,
        units: units,
        value_tolerance: 0.0,
        assumptions: assumptions
      )

    f = %{f | scan_batch: batch}

    if policy == :nominal or is_struct(policy, Parameters) or is_struct(policy, Series) do
      prepare = fn window ->
        if window.frame in [Frame.gcrf(), Frame.earth_inertial_j2000()] and
             estimated_knots(policy, window) <= window.samples do
          with {:ok, timeline} <- Timeline.prepare(policy, window.starts_at, window.ends_at),
               do: {:ok, quantity(model, kind, Keyword.put(opts, :earth_orientation, timeline))}
        else
          {:ok, f}
        end
      end

      %{f | prepare: prepare}
    else
      f
    end
  end

  # Sparse searches can span years between adjacent samples. Bound the
  # four-hour CIP and half-hour correction tables by the actual grid size.
  defp estimated_knots(policy, window) do
    span = Epoch.diff(window.ends_at, window.starts_at)
    cip = ceil(span / 14_400) + 6

    case policy do
      %Series{subdaily: [_ | _]} -> cip + ceil(span / 1800) + 7
      _ -> cip
    end
  end

  defp reading(s, i, kind) do
    status = Spectrum.spatial_status(s, i)

    cond do
      kind == :b_nt and Spectrum.coordinates(s, i).b_nt > 0 ->
        {:ok, Spectrum.coordinates(s, i).b_nt, nil, %{}}

      status == :trace_failed ->
        {:unknown, :trace_failed}

      kind == :l ->
        {:ok, Spectrum.coordinates(s, i).l, nil, %{}}

      status == :outside_l_range ->
        {:unknown, status}

      true ->
        cell = Spectrum.cell(s, i, 0)
        coverage = if kind == :integral, do: cell.integral_status, else: cell.differential_status

        if coverage == :missing_endpoint do
          {:unknown, coverage}
        else
          {:ok, Map.fetch!(cell, kind), nil, %{"coverage" => Atom.to_string(coverage)}}
        end
    end
  end

  @doc "Search an EventSearch.Source with explicit search controls. Returns windows, boundaries, peaks and uncovered intervals."
  def crossings(%Source{} = source, %Function{} = quantity, threshold, opts) do
    # Observation and prerequisite IDs belong to the threshold built below.
    preparation_opts = Keyword.drop(opts, [:record_function_observations, :sample_check])

    with {:ok, [quantity], _} <- EventSearch.prepare(source, [quantity], preparation_opts) do
      search(source, quantity, threshold, opts)
    end
  end

  defp search(source, quantity, threshold, opts) do
    f =
      Thresholds.environment("radiation.high", quantity, threshold,
        labels: %{increasing: "entry", decreasing: "exit"}
      )

    opts = Keyword.put(opts, :record_function_observations, [f.id])

    with {:ok, report} <- EventSearch.run(source, [f], opts) do
      [result] = report["results"]

      points =
        for %{"status" => "known", "epoch_s" => t, "value" => v} <-
              report["function_observations"],
            do: {t, v + threshold}

      bounds = {Epoch.to_seconds(opts[:starts_at]), Epoch.to_seconds(opts[:ends_at])}

      events = Map.new(result["events"], fn e -> {{e["epoch_s"], e["direction"]}, e} end)

      {windows, _} =
        Enum.map_reduce(result["condition_windows"], points, fn w, remaining ->
          a = w["starts_at_s"]
          b = w["ends_at_s"]

          {inside, rest} =
            remaining
            |> Enum.drop_while(fn {t, _} -> t < a end)
            |> Enum.split_while(fn {t, _} -> t <= b end)

          peak = peak(source, quantity, inside, a, b, opts[:time_tolerance_s])

          {%{
             starts_at_s: a,
             ends_at_s: b,
             entry: boundary(events, a, "increasing", elem(bounds, 0)),
             exit: boundary(events, b, "decreasing", elem(bounds, 1)),
             peak: peak
           }, rest}
        end)

      {:ok,
       %{
         windows: windows,
         uncovered_intervals: result["uncovered_intervals"],
         function: result["function"],
         time_scale: source.start.scale
       }}
    end
  end

  defp boundary(_, t, _, bound) when t == bound, do: :clipped
  defp boundary(events, t, direction, _), do: Map.get(events, {t, direction}, :unknown)

  defp peak(_, _, [], _, _, _), do: :unknown

  defp peak(source, q, inside, a, b, tol) do
    {t, v} = Enum.max_by(inside, &elem(&1, 1))

    left =
      Enum.reduce_while(inside, a, fn {x, _}, last ->
        if x < t, do: {:cont, x}, else: {:halt, last}
      end)

    right = Enum.find_value(inside, b, fn {x, _} -> if x > t, do: x end)
    refine(source, q, left, right, {v, t}, tol, 24)
  end

  defp refine(_, _, a, b, {v, t}, tol, n) when b - a <= tol or n == 0, do: %{value: v, epoch_s: t}

  defp refine(source, q, a, b, best, tol, n) do
    samples =
      for i <- 0..4 do
        t = a + (b - a) * i / 4

        with {:ok, state} <- Source.at(source, t),
             {:ok, v, _, _} <- Function.call(q, state),
             do: {v, t}
      end

    if Enum.all?(samples, fn {v, _} -> is_number(v) end) do
      {_, t} = winner = max(best, Enum.max(samples))
      width = (b - a) / 4
      refine(source, q, max(a, t - width), min(b, t + width), winner, tol, n - 1)
    else
      :unknown
    end
  end
end
