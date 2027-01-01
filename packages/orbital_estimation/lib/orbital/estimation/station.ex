defmodule Orbital.Estimation.Station do
  @moduledoc """
  Receive- or transmit-tagged ground observations. Range is in km, rates in km/s,
  frequencies in Hz and angle pairs in radians. Supply covariance in these same component units.
  """
  @behaviour Orbital.Estimation.Measurement
  alias Orbital.Estimation.Measurement
  alias Orbital.Foundation.Matrix
  alias Orbital.Estimation.Station.{Geometry, Differential, Frequency, Ionosphere, Atmosphere}
  alias Orbital.Astro.{FrameTransform, Topocentric, StationMotion}
  alias StationMotion.Site
  alias Orbital.Foundation.{Arguments, Epoch, Frame, SurfaceSite, Vector3}
  @c 299_792.458
  @frequencies [:frequency, :integrated_frequency]
  @enforce_keys [:kind, :site, :epoch, :observed, :covariance]
  defstruct @enforce_keys ++
              [
                path: :downlink,
                transmitter: nil,
                tag: :receive,
                transmit_atmosphere: nil,
                uplink_hz: nil,
                turnaround: nil,
                ionosphere: nil,
                carrier_hz: nil,
                track_id: nil,
                scaling: nil,
                interval: nil,
                reference: :end,
                modulus: 0.0,
                biases: [],
                id: nil,
                enabled: true,
                reference_frame: nil,
                atmosphere: nil,
                refraction: false
              ]

  def new(kind, site, epoch, observed, covariance, opts \\ []) do
    struct!(
      __MODULE__,
      Keyword.merge(opts,
        kind: kind,
        site: site,
        epoch: epoch,
        observed: List.wrap(observed),
        covariance: covariance
      )
    )
  end

  @doc "Build a WGS-84 SurfaceSite from ITRF Cartesian kilometres."
  def site_from_itrf(id, position, opts \\ []) do
    alias Orbital.Foundation.Ellipsoid
    {lat, lon, height} = Ellipsoid.from_cartesian(Ellipsoid.wgs84(), position)
    SurfaceSite.new!(id, lat, lon, Keyword.put(opts, :altitude_km, height))
  end

  @doc "Doppler shift in Hz for an explicit reference carrier (or its window mean)."
  def doppler_hz(received, reference, {num, den} \\ {1, 1}),
    do: reference * (num / den) - received

  @impl true
  def prepare(%__MODULE__{path: :three_way} = o, ctx), do: hd(prepare_many([o], ctx))

  def prepare(%__MODULE__{site: %SurfaceSite{}} = o, ctx) do
    with {:ok, tag, epochs, n} <- tags(o, ctx) do
      topo = Topocentric.prepare(o.site, ctx.central_body)

      finish(o, tag, epochs, n, ctx, topo)
    end
  end

  def prepare(%__MODULE__{site: %Site{}} = o, ctx), do: hd(prepare_many([o], ctx))
  def prepare(_, _), do: {:error, :invalid_station_observation}

  @impl true
  def prepare_many(observations, ctx) do
    tagged = Enum.map(observations, &{&1, tags(&1, ctx)})

    pairs =
      for {o, {:ok, _, epochs, _}} <- tagged,
          t <- epochs,
          site <- endpoints(o),
          uniq: true,
          do: {site, t}

    {moving, fixed} =
      Enum.split_with(pairs, fn {s, _} -> is_struct(s, Site) and ctx[:station_motion] != nil end)

    env = %{
      frame_policy: ctx.frame_policy,
      frame: ctx.state.frame,
      time_options: ctx.time_options
    }

    results =
      if moving == [], do: [], else: StationMotion.evaluate(ctx.station_motion, moving, env)

    cache =
      Enum.zip(moving, results)
      |> Map.new(fn {{site, _} = pair, result} ->
        value =
          with {:ok, motion} <- result,
               do: {:ok, geometry(topo(site, ctx), site.surface, motion.transform, ctx, motion)}

        {pair, value}
      end)

    shared =
      for {{_, t}, {:ok, sample}} <- Enum.zip(moving, results),
          into: %{},
          do: {t, {:ok, sample.transform}}

    cache =
      fixed
      |> Enum.group_by(&elem(&1, 1))
      |> Enum.reduce(cache, fn {t, rows}, acc ->
        tr = Map.get_lazy(shared, t, fn -> transform(ctx, t) end)

        Enum.reduce(rows, acc, fn {site, _} = pair, a ->
          value =
            with {:ok, r} <- tr, do: {:ok, geometry(topo(site, ctx), surface(site), r, ctx, nil)}

          Map.put(a, pair, value)
        end)
      end)

    for {o, result} <- tagged do
      with {:ok, tag, epochs, n} <- result,
           do: finish(o, tag, epochs, n, ctx, cache)
    end
  end

  defp endpoints(%{path: :three_way} = o), do: [o.site, o.transmitter]
  defp endpoints(o), do: [o.site]

  defp tags(%__MODULE__{site: site} = o, ctx)
       when is_struct(site, SurfaceSite) or is_struct(site, Site) do
    n = if o.kind in [:azel, :radec], do: 2, else: 1

    with :ok <- validate(o, ctx, n),
         {:ok, tag} <- Epoch.convert(o.epoch, ctx.state.epoch.scale, ctx.time_options),
         {:ok, epochs} <- epochs(o, tag),
         do: {:ok, tag, epochs, n}
  end

  defp tags(_, _), do: {:error, :invalid_station_observation}

  defp finish(o, tag, epochs, n, ctx, lookup) do
    with {:ok, sites} <- prepare_sites(o, epochs, ctx, lookup),
         bindings = if(o.biases == [], do: List.duplicate(nil, n), else: o.biases),
         params = for({id, v} <- bindings, into: %{}, do: {id, v}) do
      units =
        case o.kind do
          :range -> [:km]
          k when k in @frequencies -> [:hz]
          k when k in [:azel, :radec] -> [:rad, :rad]
          _ -> [:km_s]
        end

      {:ok,
       %Measurement{
         propagation_epoch: tag,
         epoch: o.epoch,
         epochs: epochs,
         type: o.kind,
         frame: ctx.state.frame,
         units: units,
         station_id: o.site.id,
         observed: o.observed,
         periods: periods(o),
         covariance: o.covariance,
         track_id: o.track_id,
         id: o.id,
         enabled: o.enabled,
         parameters: params,
         parameter_units:
           Map.new(for {{id, _}, unit} <- Enum.zip(bindings, units), do: {id, unit}),
         data: {o, __MODULE__.Native.pack(o, sites), bindings}
       }}
    end
  end

  defp validate(o, ctx, n) do
    cond do
      ctx.state.frame not in [Frame.gcrf(), Frame.earth_inertial_j2000()] ->
        {:error, :unsupported_station_frame}

      ctx.central_body.name != :earth or not is_number(ctx.central_body.equatorial_radius_km) ->
        {:error, :unsupported_station_body}

      not is_boolean(o.refraction) ->
        {:error, :invalid_refraction_option}

      o.reference_frame != nil and o.reference_frame != ctx.state.frame ->
        {:error, :mismatched_reference_frame}

      o.kind not in [
        :range,
        :range_rate,
        :integrated_rate,
        :frequency,
        :integrated_frequency,
        :azel,
        :radec
      ] ->
        {:error, :unsupported_observable}

      o.path not in [:downlink, :two_way, :three_way] ->
        {:error, :unsupported_path}

      o.tag not in [:receive, :transmit] or (n == 2 and o.tag == :transmit) ->
        {:error, :unsupported_transmit_tag}

      o.path == :three_way and
          (not (is_struct(o.transmitter, SurfaceSite) or is_struct(o.transmitter, Site)) or
             o.transmitter.id == o.site.id) ->
        {:error, :invalid_transmitter}

      o.path != :three_way and (o.transmitter != nil or o.transmit_atmosphere != nil) ->
        {:error, :unexpected_transmitter}

      o.path != :downlink and o.kind not in [:azel, :radec, :frequency, :integrated_frequency] and
          o.scaling not in [:round_trip, :half] ->
        {:error, :two_way_scaling_required}

      (o.path == :downlink or o.kind in @frequencies) and o.scaling != nil ->
        {:error, :invalid_scaling}

      not Matrix.vector?(o.observed, n) or not Matrix.shape?(o.covariance, n, n) ->
        {:error, :invalid_station_observation}

      not Arguments.finite_number?(o.modulus) or o.modulus < 0 ->
        {:error, :invalid_modulus}

      not valid_biases?(o.biases, n) ->
        {:error, :invalid_station_bias}

      o.kind in @frequencies or o.ionosphere != nil or o.uplink_hz != nil or o.turnaround != nil or
          o.carrier_hz != nil ->
        valid_carrier(o)

      true ->
        :ok
    end
  end

  @doc false
  def valid_carrier(o) do
    legs = if o.path == :downlink, do: [:downlink], else: [:downlink, :uplink]

    cond do
      o.ionosphere != nil and
          (not is_map(o.ionosphere) or map_size(o.ionosphere) == 0 or
             Map.keys(o.ionosphere) -- legs != [] or
             Enum.any?(Map.values(o.ionosphere), &is_nil/1) or o.kind in [:azel, :radec]) ->
        {:error, :invalid_ionosphere}

      o.carrier_hz != nil ->
        if is_map(o.carrier_hz) and is_map(o.ionosphere) and o.kind not in @frequencies and
             is_nil(o.uplink_hz) and is_nil(o.turnaround) and
             Map.keys(o.carrier_hz) -- legs == [] and
             Enum.all?(Map.keys(o.ionosphere), &positive?(o.carrier_hz[&1])) and
             Enum.all?(Map.values(o.carrier_hz), &positive?/1),
           do: :ok,
           else: {:error, :invalid_leg_carriers}

      not (positive?(o.uplink_hz) or is_struct(o.uplink_hz, Frequency)) ->
        {:error, :carrier_frequency_required}

      o.path == :downlink and o.turnaround != nil ->
        {:error, :unexpected_turnaround}

      o.path != :downlink and
          not match?(
            {a, b} when is_integer(a) and a > 0 and is_integer(b) and b > 0,
            o.turnaround
          ) ->
        {:error, :turnaround_required}

      true ->
        :ok
    end
  end

  defp positive?(x), do: is_number(x) and x > 0
  defp valid_biases?([], _), do: true

  defp valid_biases?(bs, n) when is_list(bs) and length(bs) == n do
    Enum.all?(bs, fn
      nil -> true
      {id, v} -> id != nil and Arguments.finite_number?(v)
      _ -> false
    end) and
      length(Enum.uniq_by(Enum.reject(bs, &is_nil/1), &elem(&1, 0))) ==
        length(Enum.uniq(Enum.reject(bs, &is_nil/1)))
  end

  defp valid_biases?(_, _), do: false

  defp epochs(%{kind: kind, interval: i, reference: ref}, tag)
       when kind in [:integrated_rate, :integrated_frequency] and is_number(i) and i > 0 and
              ref in [:start, :middle, :end] do
    {a, b} =
      case ref do
        :end -> {-i, 0}
        :middle -> {-i / 2, i / 2}
        :start -> {0, i}
      end

    s = Epoch.add(tag, a)
    e = Epoch.add(tag, b)

    if Epoch.compare(e, s) == :gt,
      do: {:ok, [s, e]},
      else: {:error, :collapsed_interval}
  end

  defp epochs(%{kind: k}, _) when k in [:integrated_rate, :integrated_frequency],
    do: {:error, :invalid_integration_interval}

  defp epochs(_, tag), do: {:ok, [tag]}

  defp surface(%Site{surface: site}), do: site
  defp surface(site), do: site

  defp topo(%Site{surface: site, position_km: r}, _),
    do: Topocentric.prepare(r, site.latitude_deg, site.longitude_deg)

  defp topo(site, ctx), do: Topocentric.prepare(site, ctx.central_body)

  defp transform(ctx, t) do
    policy = if is_function(ctx.frame_policy, 1), do: ctx.frame_policy.(t), else: ctx.frame_policy
    FrameTransform.prepare(Frame.itrf(), ctx.state.frame, t, policy)
  end

  defp geometry(topo, site, tr, ctx, motion, atm \\ nil, refraction \\ false) do
    {r, dr} =
      if motion do
        {Vector3.add(topo.origin, Vector3.scale(motion.displacement_m, 0.001)),
         Vector3.scale(motion.velocity_m_s, 0.001)}
      else
        {topo.origin, {0, 0, 0}}
      end

    {p, v} = FrameTransform.apply(tr, r, dr)
    {e, n, u} = topo.basis
    omega = Vector3.scale(tr.omega, -1)
    spin = Vector3.norm(omega)

    %{
      origin: p,
      atmosphere: atm,
      refraction: refraction,
      height: site.altitude_km,
      velocity: v,
      drift: if(motion, do: FrameTransform.position(tr, dr)),
      east: FrameTransform.position(tr, e),
      north: FrameTransform.position(tr, n),
      up: FrameTransform.position(tr, u),
      body: ctx.central_body,
      min_sin: :math.sin(site.minimum_elevation_deg * :math.pi() / 180),
      omega: omega,
      spin: spin,
      axis: if(spin > 0, do: Vector3.scale(omega, 1 / spin), else: omega)
    }
  end

  defp prepare_sites(o, [t], ctx, lookup) do
    with {:ok, site} <- prepare_site(o, t, ctx, lookup), do: {:ok, %{t => site}}
  end

  defp prepare_sites(o, [s, e], ctx, lookup) do
    with {:ok, start} <- prepare_site(o, s, ctx, lookup),
         {:ok, stop} <- prepare_site(o, e, ctx, lookup),
         do: {:ok, %{s => start, e => stop}}
  end

  defp prepare_site(
         %{tag: :receive, atmosphere: nil, ionosphere: nil, path: path, kind: kind} = o,
         t,
         ctx,
         lookup
       )
       when path != :three_way and kind not in @frequencies,
       do: lookup(lookup, o, t, ctx, nil)

  defp prepare_site(o, t, ctx, lookup) do
    delays = if o.kind not in [:azel, :radec], do: o.atmosphere

    with {:ok, atm} <- Atmosphere.prepare(delays, surface(o.site), t, ctx.time_options),
         {:ok, site} <- lookup(lookup, o, t, ctx, atm),
         {:ok, site} <- path_site(site, o, t, ctx, lookup),
         do: radio(site, o, t, ctx)
  end

  defp path_site(site, %{path: :three_way} = o, t, ctx, cache) do
    with {:ok, tx} <- Map.fetch!(cache, {o.transmitter, t}),
         {:ok, atm} <-
           Atmosphere.prepare(o.transmit_atmosphere, surface(o.transmitter), t, ctx.time_options) do
      {:ok, Map.put(site, :tx, %{tx | atmosphere: atm})}
    end
  end

  defp path_site(site, _, _, _, _), do: {:ok, site}

  defp radio(site, %{ionosphere: nil, kind: k, tag: tag}, _, _) when k not in @frequencies,
    do: {:ok, if(tag == :receive, do: site, else: Map.put(site, :tag, tag))}

  defp radio(site, o, t, ctx) do
    with {:ok, time} <- Epoch.convert(t, :tai, ctx.time_options),
         {:ok, down} <- Ionosphere.prepare(o.ionosphere[:downlink], t, ctx.time_options),
         {:ok, up} <- Ionosphere.prepare(o.ionosphere[:uplink], t, ctx.time_options) do
      {a, b} = o.turnaround || {1, 1}
      ion = if o.ionosphere, do: %{downlink: down, uplink: up}
      nominal = if o.carrier_hz, do: Map.new(o.carrier_hz, fn {key, f} -> {key, {f, 0}} end)

      {:ok,
       Map.merge(site, %{
         tag: o.tag,
         time: time,
         profile: o.uplink_hz,
         ratio: a / b,
         iono: ion,
         nominal: nominal
       })}
    end
  end

  defp lookup(%Topocentric{} = topo, o, t, ctx, atm) do
    with {:ok, tr} <- transform(ctx, t),
         do: {:ok, geometry(topo, o.site, tr, ctx, nil, atm, o.refraction)}
  end

  defp lookup(cache, o, t, _, atm) do
    with {:ok, site} <- Map.fetch!(cache, {o.site, t}) do
      if is_nil(atm) and not o.refraction,
        do: {:ok, site},
        else: {:ok, %{site | atmosphere: atm, refraction: o.refraction}}
    end
  end

  @impl true
  def evaluate(%Measurement{data: {o, sites, bindings}} = m, states, params) do
    result =
      case __MODULE__.Native.predict(m.epochs, o, sites, states) do
        :ground -> predict(m.epochs, o, sites, states)
        other -> other
      end

    with {:ok, y, blocks} <- result do
      pred =
        Enum.zip_with(y, bindings, fn val, b ->
          if b, do: val + Map.fetch!(params, elem(b, 0)), else: val
        end)

      direct =
        Map.new(m.parameters, fn {key, _} ->
          {key, Enum.map(bindings, fn b -> if b && elem(b, 0) == key, do: 1, else: 0 end)}
        end)

      {:ok, %{predicted: pred, state_partials: blocks, parameter_partials: direct}}
    end
  end

  defp periods(%{kind: kind}) when kind in [:azel, :radec], do: [2 * :math.pi(), nil]
  defp periods(%{kind: :range, modulus: m}) when m > 0, do: [m]
  defp periods(_), do: nil

  defp sample(t, o, sites, states) do
    angle = o.kind in [:azel, :radec]
    path = if angle, do: :downlink, else: o.path
    factor = if !angle and o.scaling == :half, do: 0.5, else: 1

    with {:ok, ds} <- Geometry.evaluate(Map.fetch!(states, t), sites[t], path, o.kind) do
      ds = Enum.map(ds, &Differential.mul(&1, factor))
      {:ok, Enum.map(ds, &Differential.value/1), Enum.map(ds, &Differential.row/1)}
    end
  end

  defp predict([t], o, sites, states) do
    with {:ok, v, h} <- sample(t, o, sites, states), do: {:ok, v, [{t, h}]}
  end

  defp predict([s, e], %{kind: :integrated_frequency} = o, sites, states) do
    dt = Epoch.diff(e, s)
    receive = o.tag == :receive

    with {:ok, [a], [ha]} <- sample(s, o, sites, states),
         {:ok, [b], [hb]} <- sample(e, o, sites, states),
         start = {sites[s].time, if(receive, do: -a / @c, else: 0)},
         stop = {sites[e].time, if(receive, do: -b / @c, else: 0)},
         {:ok, cycles, f, g} <- Frequency.integral(o.uplink_hz, start, stop, dt) do
      duration = if receive, do: dt, else: dt + (b - a) / @c
      ratio = sites[s].ratio
      mean = ratio * cycles / duration
      # Differentiate the integration bounds on receive tags and the
      # elapsed receive time in the denominator on transmit tags.
      {x, y} = if receive, do: {ratio * f, ratio * g}, else: {mean, mean}
      scale = 1 / (@c * duration)

      {:ok, [mean],
       [{s, [Enum.map(ha, &(&1 * x * scale))]}, {e, [Enum.map(hb, &(-&1 * y * scale))]}]}
    end
  end

  defp predict([s, e], o, sites, states) do
    with {:ok, [a], [ha]} <- sample(s, o, sites, states),
         {:ok, [b], [hb]} <- sample(e, o, sites, states) do
      dt = Epoch.diff(e, s)
      {:ok, [(b - a) / dt], [{s, [Enum.map(ha, &(-&1 / dt))]}, {e, [Enum.map(hb, &(&1 / dt))]}]}
    end
  end
end
