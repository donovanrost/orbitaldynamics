defmodule Orbital.Estimation.Station.Native do
  @moduledoc false
  alias Orbital.Estimation.Native
  alias Orbital.Foundation.Epoch

  # Keep each radio model whole. Its shifted carrier knots and dispersive
  # delays must be evaluated together on the split ground time scale.
  def pack(%{kind: k, ionosphere: nil, carrier_hz: nil, uplink_hz: nil, turnaround: nil}, sites)
      when k in [:range, :range_rate, :integrated_rate, :azel, :radec] do
    Map.new(sites, fn {t, s} ->
      tx = if k not in [:azel, :radec], do: Map.get(s, :tx)

      if encodable?(s) and (is_nil(tx) or encodable?(tx)) do
        {t, Map.put(s, :packed, {encode(s), if(tx, do: encode(tx))})}
      else
        {t, s}
      end
    end)
  end

  def pack(_, sites), do: sites

  # Delay series can contain arbitrary positive integers. Extremely large
  # entries must not fail during preparation of a disabled observation.
  defp encodable?(%{atmosphere: nil}), do: true

  defp encodable?(%{atmosphere: a}) do
    Enum.all?([a.dry_delay, a.wet_delay], fn {v, r} ->
      Enum.all?([v, r], fn x -> is_float(x) or abs(x) <= 9_007_199_254_740_991 end)
    end)
  end

  defp encode(s) do
    a = s.atmosphere
    flags = if(s.drift, do: 1, else: 0) + if(a, do: 2, else: 0) + if(s.refraction, do: 4, else: 0)

    vectors =
      for {x, y, z} <- [s.origin, s.velocity, s.east, s.north, s.up, s.omega, s.axis],
          into: <<>>,
          do: <<x::float-little-64, y::float-little-64, z::float-little-64>>

    scalars =
      for x <- [
            s.spin,
            s.min_sin,
            s.body.mu_km3_s2,
            s.body.j2 || 0,
            s.body.equatorial_radius_km,
            s.height
          ],
          into: <<>>,
          do: <<x::float-little-64>>

    drift =
      case s.drift do
        nil -> <<>>
        {x, y, z} -> <<x::float-little-64, y::float-little-64, z::float-little-64>>
      end

    weather =
      if a do
        for {x, y} <- a.hydro ++ a.wet ++ [a.dry_delay, a.wet_delay],
            into: <<>>,
            do: <<x::float-little-64, y::float-little-64>>
      else
        <<>>
      end

    height = if a, do: <<a.height::float-little-64>>, else: <<>>
    <<flags, vectors::binary, scalars::binary, drift::binary, weather::binary, height::binary>>
  end

  defp sample(sites, states, t) do
    with %{packed: {rx, tx}} <- Map.fetch!(sites, t),
         {:ok, %{position_km: {a, b, c} = r, velocity_km_s: {d, e, f} = v}}
         when is_float(a) and is_float(b) and is_float(c) and is_float(d) and is_float(e) and
                is_float(f) <- Map.fetch(states, t) do
      {:ok, {rx, tx, {r, v}}}
    else
      _ -> :ground
    end
  end

  def predict([t | rest], o, sites, states) do
    config =
      if o.kind in [:azel, :radec], do: {:downlink, o.tag, nil}, else: {o.path, o.tag, o.scaling}

    # A missing endpoint falls through to the original lazy lookup. An
    # invalid first leg must win over a missing second state.
    with {:ok, first} <- sample(sites, states, t),
         {:ok, last} <- endpoint(rest, sites, states, t) do
      case Native.station_observation({o.kind, config, first, last}) do
        {:ok, y, h, nil} -> {:ok, y, [{t, h}]}
        {:ok, y, h, k} -> {:ok, y, [{t, h}, {hd(rest), k}]}
        {:invalid, _} = invalid -> invalid
        :arithmetic -> raise ArithmeticError
        :malformed -> raise ArgumentError, "invalid prepared station observation"
      end
    end
  end

  defp endpoint([], _, _, _), do: {:ok, nil}

  defp endpoint([e], sites, states, t) do
    with {:ok, last} <- sample(sites, states, e), do: {:ok, {last, Epoch.diff(e, t)}}
  end
end
