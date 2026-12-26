defmodule Orbital.Astro.StationMotion do
  @moduledoc """
  Sparse ITRF station displacement and coordinate velocity. The model map
  lists `:plate`, `:solid`, `:ocean` and/or `:pole` in `:models`. Solid tides
  also require prepared geocentric `:sun` and `:moon` ephemeris states.

  `evaluate/3` accepts ordered `{Site, Epoch}` requests and an environment
  with `:frame_policy` (an Earth orientation timeline), optional inertial
  `:frame` (default GCRF) and `:time_options`. Each result is
  `{:ok, %{displacement_m: ..., velocity_m_s: ..., transform: ...}}` or
  `{:error, reason}`. The transform maps ITRF to the chosen inertial frame.
  """
  alias Orbital.Astro.{FrameTransform, Topocentric}
  alias Orbital.Astro.EarthOrientation.{Matrix, Series, Timeline}
  alias Orbital.Astro.StationMotion.{Site, Solid, Ocean}
  alias Orbital.Astro.Tides.{Arguments, Bodies}
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.Foundation.Vector3, as: V
  @year 31_557_600
  @models %{
    plate: :linear_itrf,
    solid: :iers2010_dehant,
    ocean: :hardisp_342_j2000,
    pole: :iers2018_secular
  }
  @zero {{0.0, 0.0, 0.0}, {0.0, 0.0, 0.0}}

  def validate(%{models: models} = config) when is_list(models) do
    cond do
      Map.keys(config) -- [:models, :sun, :moon, :backend] != [] or
          models -- Map.keys(@models) != [] ->
        {:error, :invalid_station_motion}

      Map.get(config, :backend, :elixir) not in [:native, :elixir] ->
        {:error, :invalid_station_backend}

      :ocean in models and config[:backend] == :native and not __MODULE__.Native.available?() ->
        {:error, :ocean_loading_not_loaded}

      :solid in models ->
        Bodies.validate(config)

      true ->
        :ok
    end
  end

  def validate(_), do: {:error, :invalid_station_motion}

  def describe(config, sites) do
    sources =
      if :solid in config.models, do: %{sun: config.sun.identity, moon: config.moon.identity}

    %{
      models: Map.take(@models, config.models),
      backend: Map.get(config, :backend, :elixir),
      sources: sources,
      sites: sites |> Enum.uniq() |> Enum.map(&Site.describe/1) |> Enum.sort()
    }
  end

  def evaluate(config, requests, env) do
    requests
    |> Enum.with_index()
    |> Enum.group_by(fn {{_, t}, _} -> t end)
    |> Map.values()
    |> List.flatten()
    |> then(fn ordered ->
      pairs = Stream.map(ordered, &elem(&1, 0))
      Enum.zip_with(ordered, stream(config, pairs, env), fn {_, i}, result -> {i, result} end)
    end)
    |> List.keysort(0)
    |> Enum.map(&elem(&1, 1))
  end

  @doc """
  Lazy ordered evaluation for long arcs. Group requests by epoch to share
  each sample. Retains one epoch and the prepared sites seen so far.
  """
  def stream(config, requests, env) do
    opts = Map.get(env, :time_options, [])
    frame = Map.get(env, :frame, Frame.gcrf())

    case validate(config) do
      :ok ->
        Stream.transform(requests, {%{}, nil, nil}, fn {site, t}, {sites, last, sample} ->
          {prepared, sites} =
            case Map.fetch(sites, site) do
              {:ok, p} ->
                {p, sites}

              :error ->
                p = prepare(site, config, opts)
                {p, Map.put(sites, site, p)}
            end

          current =
            if t == last and sample != nil,
              do: sample,
              else: epoch(config, t, env[:frame_policy], frame, opts)

          result = with {:ok, s} <- prepared, {:ok, e} <- current, do: evaluate_site(s, e)
          {[result], {sites, t, current}}
        end)

      error ->
        Stream.map(requests, fn _ -> error end)
    end
  end

  defp prepare(%Site{} = site, %{models: models} = config, opts) do
    with {:ok, plate} <- plate(site, :plate in models, opts),
         true <- :ocean not in models or not is_nil(site.blq) do
      surface = site.surface

      ocean =
        if :ocean in models do
          topo =
            Topocentric.prepare(site.position_km, surface.latitude_deg, surface.longitude_deg)

          {Ocean.prepare(site.blq, Map.get(config, :backend, :elixir)),
           Matrix.transpose(topo.basis)}
        end

      {:ok, %{plate: plate, basis: Solid.basis(site.position_km), ocean: ocean}}
    else
      false -> {:error, :blq_required}
      e -> e
    end
  end

  defp prepare(_, _, _), do: {:error, :station_motion_site_required}
  defp plate(_, false, _), do: {:ok, nil}
  defp plate(%{reference_epoch: nil}, true, _), do: {:error, :plate_velocity_and_epoch_required}

  defp plate(site, true, opts) do
    with {:ok, t} <- Epoch.convert(site.reference_epoch, :tt, opts),
         do: {:ok, {t, V.scale(site.velocity_m_year, 1 / @year)}}
  end

  defp epoch(config, t, policy, frame, opts) do
    tl = if is_function(policy, 1), do: policy.(t), else: policy
    models = config.models

    with :ok <- check_policy(tl, models),
         {:ok, p, _} <- FrameTransform.Tree.timeline_parameters(tl, t),
         {:ok, tr} <- FrameTransform.prepare(Frame.itrf(), frame, t, {:iers, p, tl.cip}),
         tt = Epoch.to_seconds(tr.tt),
         ut = Epoch.to_seconds(tr.ut1),
         {:ok, solid} <- solid(config, tr, frame, opts, tt, ut) do
      ocean =
        if :ocean in models,
          do:
            Ocean.epoch(
              Arguments.at(:tdfrph, tt, ut, 1 + p.ut1_rate),
              Map.get(config, :backend, :elixir)
            )

      pole = if :pole in models, do: pole_parameters(p, tt)
      {:ok, %{tr: tr, solid: solid, ocean: ocean, pole: pole}}
    end
  end

  defp check_policy(tl, models) do
    cond do
      :pole in models and not match?(%Timeline{source: %Series{}}, tl) ->
        {:error, :measured_eop_required}

      not is_struct(tl, Timeline) ->
        {:error, :station_timeline_required}

      true ->
        :ok
    end
  end

  defp solid(config, tr, frame, opts, tt, ut) do
    if :solid in config.models do
      with {:ok, {sun, moon}} <- Bodies.sample(config, tr, frame, opts),
           do: {:ok, Solid.samples(metres(sun), metres(moon), tt, ut)}
    else
      {:ok, nil}
    end
  end

  defp metres({r, v}), do: {V.scale(r, 1000), V.scale(v, 1000)}

  defp pole_parameters(p, tt) do
    {xs, ys} = Arguments.secular_pole(tt)
    {dx, dy, _, _} = p.pole_rates
    k = 648_000 / :math.pi()

    {{p.xp_rad * k - xs, ys - p.yp_rad * k},
     {dx * k - 0.001677 / @year, 0.003460 / @year - dy * k}}
  end

  @doc false
  def pole({s, c, cl, sl} = basis, {m1, m2}) do
    r = m1 * cl + m2 * sl

    Solid.cartesian(
      basis,
      0.009 * s * (m1 * sl - m2 * cl),
      0.009 * (s * s - c * c) * r,
      -0.033 * 2 * s * c * r
    )
  end

  defp evaluate_site(s, e) do
    state =
      case s.plate do
        nil -> @zero
        {ref, v} -> {V.scale(v, Epoch.diff(e.tr.tt, ref)), v}
      end

    state = if e.solid, do: add(state, Solid.state(s.basis, e.solid)), else: state

    state =
      if e.pole do
        {m, dm} = e.pole
        add(state, {pole(s.basis, m), pole(s.basis, dm)})
      else
        state
      end

    {r, v} =
      if e.ocean do
        {coeff, matrix} = s.ocean
        {a, b} = Ocean.state(coeff, e.ocean)
        add(state, {enu(matrix, a), enu(matrix, b)})
      else
        state
      end

    {:ok, %{displacement_m: r, velocity_m_s: v, transform: e.tr}}
  end

  defp add({a, b}, {c, d}), do: {V.add(a, c), V.add(b, d)}
  defp enu(matrix, {u, w, s}), do: Matrix.rotate(matrix, {-w, -s, u})
end
