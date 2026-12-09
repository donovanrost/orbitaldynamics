defmodule Orbital.MissionReference.ReferenceResolution.NativeIntervals do
  @moduledoc false
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.{Epoch, Vector3}
  alias Orbital.MissionReference.ReferenceResolution.SiteIndex
  alias Orbital.Reflector.Models.Illumination
  alias Illumination.Native

  def sites(requests, payload, scene) do
    for %{model: Illumination, subject: %{altitude_km: h} = target, segment: nil} = q <- requests,
        h == 0,
        {:ok, session, _} <- [Illumination.prepare(q, payload, scene)] do
      {{target.latitude_deg, target.longitude_deg}, {q.id, pack_site(session)}}
    end
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  def interiors(anchors, scene, rates, tree, by_site) do
    {_, _, lookback} = rates

    Stream.concat([nil], anchors)
    |> Stream.chunk_every(3, 1, :discard)
    |> Enum.reduce(%{}, fn [prev, a, b], acc ->
      classify(prev, a, b, scene, rates, tree, by_site)
      |> Enum.reduce(acc, fn
        {{id, packed}, left, right, flag, _}, acc when flag in [1, 3] ->
          start = if flag == 1, do: max(left, a.epoch.seconds_since_j2000 + lookback), else: left

          if start < right do
            Map.update(acc, id, {packed, [{start, right}]}, fn
              {key, [{first, ^start} | rest]} -> {key, [{first, right} | rest]}
              {key, spans} -> {key, [{start, right} | spans]}
            end)
          else
            acc
          end

        _, acc ->
          acc
      end)
    end)
    |> Map.new(fn {id, {key, rev}} -> {id, {key, Enum.reverse(rev)}} end)
  end

  def classify(prev, a, b, scene, {omega, rate, l}, tree, by_site) do
    t = a.epoch.seconds_since_j2000
    h = b.epoch.seconds_since_j2000 - t

    radius = scene.body.equatorial_radius_km
    accel = scene.body.mu_km3_s2 / (radius * radius) * (1 + 6 * abs(scene.body.j2))

    {:ok, env} =
      scene.environment_provider.at(Epoch.shift(a.epoch, h / 2), scene.environment_config)

    sun = Orbital.Foundation.Arguments.unit!(env.sun_direction, "Sun")

    history = history_error(prev, a, l, accel, radius)

    block =
      pack(
        Tuple.to_list(SphericalScene.fixed(env, a.position_km)) ++
          Tuple.to_list(SphericalScene.fixed(env, a.velocity_km_s)) ++
          Tuple.to_list(SphericalScene.fixed(env, b.position_km)) ++
          Tuple.to_list(SphericalScene.fixed(env, sun)) ++
          [0.0, h, omega, rate, accel, radius, l, history]
      )

    center = Vector3.add(a.position_km, Vector3.scale(a.velocity_km_s, h / 2))
    fixed = SphericalScene.fixed(env, center)

    reach =
      max(
        Vector3.norm(a.velocity_km_s) * h / 2 + accel * h * h / 2,
        Vector3.norm(Vector3.subtract(center, b.position_km))
      ) + Vector3.norm(center) * omega * h / 2 + 1.0e-5

    candidates =
      if Vector3.norm(a.position_km) - h * (Vector3.norm(a.velocity_km_s) + h * accel) >
           radius + 1.0e-6 do
        SiteIndex.intervals(tree, [{t, t + h, fixed, reach}], radius) |> Map.keys()
      else
        Map.keys(by_site)
      end

    rows = Enum.flat_map(candidates, &Map.get(by_site, &1, []))

    flags =
      Native.classify_interval(block, IO.iodata_to_binary(Enum.map(rows, &elem(&1, 1))))

    {runs, <<>>} =
      Enum.map_reduce(rows, flags, fn row, <<n, rest::binary>> ->
        <<entries::binary-size(^n * 3), tail::binary>> = rest

        {runs, 16} =
          Enum.map_reduce(for(<<last, flag, why <- entries>>, do: {last, flag, why}), 0, fn {last,
                                                                                             flag,
                                                                                             why},
                                                                                            first ->
            {{row, t + h * first / 16, t + h * last / 16, flag, why}, last}
          end)

        {runs, tail}
      end)

    List.flatten(runs)
  end

  defp history_error(nil, _, _, _, _), do: -1.0

  defp history_error(prev, anchor, lookback, accel, radius) do
    h = anchor.epoch.seconds_since_j2000 - prev.epoch.seconds_since_j2000

    if h >= lookback and
         Vector3.norm(prev.position_km) - h * (Vector3.norm(prev.velocity_km_s) + h * accel) >
           radius + 1.0e-6 do
      line_end = Vector3.add(prev.position_km, Vector3.scale(prev.velocity_km_s, h))
      join = Vector3.norm(Vector3.subtract(line_end, anchor.position_km))
      dv = Vector3.norm(Vector3.subtract(prev.velocity_km_s, anchor.velocity_km_s))
      accel * h * h / 2 + join + lookback * dv + 1.0e-6
    else
      -1.0
    end
  end

  defp pack(values), do: for(x <- values, into: <<>>, do: <<x::float-64>>)
  defp radians(x), do: x * :math.pi() / 180

  def pack_site(s) do
    lat = radians(s.target.latitude_deg)
    lon = radians(s.target.longitude_deg)

    pack([
      :math.cos(lat) * :math.cos(lon),
      :math.cos(lat) * :math.sin(lon),
      :math.sin(lat),
      2000 * :math.tan(radians(s.solar_angle / 2)),
      :math.sin(radians(max(s.min_elevation, s.solar_angle / 2))),
      :math.sin(radians(s.max_sun_elevation)),
      :math.cos(radians(s.max_incidence)),
      s.dimension,
      2000 * s.target_radius,
      s.min_irradiance,
      s.solar_flux * s.area * s.reflectivity * s.transmission,
      s.max_rate
    ])
  end
end
