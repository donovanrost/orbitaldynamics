defmodule Orbital.Estimation.Station do
  @moduledoc """
  Receive-tagged ground observations. Range is in km, rates in km/s and
  angle pairs in radians. Supply covariance in these same component units.
  """
  @behaviour Orbital.Estimation.Measurement
  alias Orbital.Estimation.Measurement
  alias Orbital.Foundation.Matrix
  alias Orbital.Estimation.Station.{Geometry, Differential}
  alias Orbital.Astro.{FrameTransform, Topocentric}
  alias Orbital.Foundation.{Arguments, Epoch, Frame, SurfaceSite, Vector3}
  @enforce_keys [:kind, :site, :epoch, :observed, :covariance]
  defstruct @enforce_keys ++
              [
                path: :downlink,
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

  @impl true
  def prepare(%__MODULE__{site: %SurfaceSite{}} = o, ctx) do
    n = if o.kind in [:azel, :radec], do: 2, else: 1

    with :ok <- validate(o, ctx, n),
         {:ok, tag} <- Epoch.convert(o.epoch, ctx.state.epoch.scale, ctx.time_options),
         {:ok, epochs} <- epochs(o, tag),
         {:ok, sites} <- prepare_sites(o, epochs, ctx),
         bindings = if(o.biases == [], do: List.duplicate(nil, n), else: o.biases),
         params = for({id, v} <- bindings, into: %{}, do: {id, v}) do
      units =
        case o.kind do
          :range -> [:km]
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
         covariance: o.covariance,
         track_id: o.track_id,
         id: o.id,
         enabled: o.enabled,
         parameters: params,
         parameter_units:
           Map.new(for {{id, _}, unit} <- Enum.zip(bindings, units), do: {id, unit}),
         data: {o, sites, bindings}
       }}
    end
  end

  def prepare(_, _), do: {:error, :invalid_station_observation}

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

      o.kind not in [:range, :range_rate, :integrated_rate, :azel, :radec] ->
        {:error, :unsupported_observable}

      o.path not in [:downlink, :two_way] ->
        {:error, :unsupported_path}

      o.path == :two_way and o.kind not in [:azel, :radec] and
          o.scaling not in [:round_trip, :half] ->
        {:error, :two_way_scaling_required}

      o.path == :downlink and o.scaling != nil ->
        {:error, :invalid_scaling}

      not Matrix.vector?(o.observed, n) or not Matrix.shape?(o.covariance, n, n) ->
        {:error, :invalid_station_observation}

      not Arguments.finite_number?(o.modulus) or o.modulus < 0 ->
        {:error, :invalid_modulus}

      not valid_biases?(o.biases, n) ->
        {:error, :invalid_station_bias}

      true ->
        :ok
    end
  end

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

  defp epochs(%{kind: :integrated_rate, interval: i, reference: ref}, tag)
       when is_number(i) and i > 0 and ref in [:start, :middle, :end] do
    {a, b} =
      case ref do
        :end -> {-i, 0}
        :middle -> {-i / 2, i / 2}
        :start -> {0, i}
      end

    s = Epoch.shift(tag, a)
    e = Epoch.shift(tag, b)

    if e.seconds_since_j2000 > s.seconds_since_j2000,
      do: {:ok, [s, e]},
      else: {:error, :collapsed_interval}
  end

  defp epochs(%{kind: :integrated_rate}, _), do: {:error, :invalid_integration_interval}
  defp epochs(_, tag), do: {:ok, [tag]}

  defp prepare_sites(o, epochs, ctx) do
    topo = Topocentric.prepare(o.site, ctx.central_body)
    delays = if o.kind in [:range, :range_rate, :integrated_rate], do: o.atmosphere

    Enum.reduce_while(epochs, {:ok, %{}}, fn t, {:ok, acc} ->
      policy =
        if is_function(ctx.frame_policy, 1), do: ctx.frame_policy.(t), else: ctx.frame_policy

      with {:ok, atm} <-
             Orbital.Estimation.Station.Atmosphere.prepare(
               delays,
               o.site,
               t,
               ctx.time_options
             ),
           {:ok, tr} <- FrameTransform.prepare(Frame.itrf(), ctx.state.frame, t, policy) do
        {p, v} = FrameTransform.apply(tr, topo.origin, {0, 0, 0})
        {e, n, u} = topo.basis
        omega = Vector3.scale(tr.omega, -1)
        spin = Vector3.norm(omega)

        site = %{
          origin: p,
          atmosphere: atm,
          refraction: o.refraction,
          height: o.site.altitude_km,
          velocity: v,
          east: FrameTransform.position(tr, e),
          north: FrameTransform.position(tr, n),
          up: FrameTransform.position(tr, u),
          body: ctx.central_body,
          min_sin: :math.sin(o.site.minimum_elevation_deg * :math.pi() / 180),
          omega: omega,
          spin: spin,
          axis: if(spin > 0, do: Vector3.scale(omega, 1 / spin), else: omega)
        }

        {:cont, {:ok, Map.put(acc, t, site)}}
      else
        err -> {:halt, err}
      end
    end)
  end

  @impl true
  def evaluate(%Measurement{data: {o, sites, bindings}} = m, states, params) do
    with {:ok, y, blocks} <- predict(m.epochs, o, sites, states) do
      pred =
        Enum.zip_with(y, bindings, fn val, b ->
          if b, do: val + Map.fetch!(params, elem(b, 0)), else: val
        end)

      direct =
        Map.new(m.parameters, fn {key, _} ->
          {key, Enum.map(bindings, fn b -> if b && elem(b, 0) == key, do: 1, else: 0 end)}
        end)

      [r | rest] = Matrix.sub(m.observed, pred)

      period =
        cond do
          o.kind in [:azel, :radec] -> 2 * :math.pi()
          o.kind == :range -> o.modulus
          true -> 0
        end

      residual = [if(period > 0, do: r - period * round(r / period), else: r) | rest]

      {:ok,
       %{predicted: pred, state_partials: blocks, parameter_partials: direct, residual: residual}}
    end
  end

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

  defp predict([s, e], o, sites, states) do
    with {:ok, [a], [ha]} <- sample(s, o, sites, states),
         {:ok, [b], [hb]} <- sample(e, o, sites, states) do
      dt = e.seconds_since_j2000 - s.seconds_since_j2000
      {:ok, [(b - a) / dt], [{s, [Enum.map(ha, &(-&1 / dt))]}, {e, [Enum.map(hb, &(&1 / dt))]}]}
    end
  end
end
