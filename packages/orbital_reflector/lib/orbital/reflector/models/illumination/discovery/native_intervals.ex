defmodule Orbital.Reflector.Models.Illumination.Discovery.NativeIntervals do
  @behaviour Orbital.MissionAnalysis.Discovery.Native
  @moduledoc false
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.{Epoch, Vector3}
  alias Orbital.MissionAnalysis.Discovery.SiteIndex
  alias Orbital.Reflector.Models.Illumination
  alias Illumination.Native

  def available?, do: Native.point_backend() == {:native, 9}
  defdelegate run(source, inputs, refinement, policy), to: Illumination.Search

  def sites(requests, payload, scene) do
    for %{model: Illumination, subject: %{altitude_km: h} = target, segment: nil} = q <- requests,
        is_number(h),
        {:ok, session, _} <- [Illumination.prepare(q, payload, scene)] do
      {SiteIndex.key(target), {q.id, pack_site(session)}}
    end
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  # Index whole anchor cells by their left epoch. One extra bucket on either
  # side preserves runs at request edges, including lookback across a join.
  # Long requests use a single tree to bound the index independently of span.
  @bucket 1800
  def index(requests, payload, scene, step, lookback) do
    sites = sites(requests, payload, scene)

    if step >= 15 and step <= 60 and length(requests) in 1..4096 and
         Enum.sum(Enum.map(Map.values(sites), &length/1)) == length(requests) do
      by_id =
        for {key, entries} <- sites,
            {id, packed} <- entries,
            into: %{},
            do: {id, {key, id, packed}}

      keys = Enum.map(requests, &Map.fetch!(by_id, &1.id)) |> List.to_tuple()
      halo = max(step, 30) + lookback

      rows =
        for q <- requests, into: <<>> do
          {_, _, packed} = Map.fetch!(by_id, q.id)
          <<packed::binary, q.starts_at_s - halo::float, q.ends_at_s + halo::float>>
        end

      {:packed, keys, rows, sites}
    else
      buckets(requests, sites, scene, step, lookback)
    end
  end

  defp buckets(requests, sites, scene, step, lookback) do
    eligible =
      Enum.filter(requests, fn q ->
        Map.has_key?(sites, SiteIndex.key(q.subject))
      end)

    halo = max(@bucket, step + lookback)

    if Enum.any?(eligible, &(&1.ends_at_s - &1.starts_at_s + 2 * halo > 24 * @bucket)) do
      {:all, sites}
    else
      for q <- eligible,
          i <-
            floor((q.starts_at_s - halo - step) / @bucket)..floor((q.ends_at_s + halo) / @bucket) do
        {i, q}
      end
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Map.new(fn {i, group} ->
        keys = Enum.map(group, &SiteIndex.key(&1.subject))
        {i, {SiteIndex.new(group, scene.body), Map.take(sites, keys)}}
      end)
    end
  end

  def interiors(anchors, scene, rates, tree, {:packed, _, _, sites}),
    do: interiors(anchors, scene, rates, tree, {:all, sites})

  def interiors(anchors, scene, rates, tree, index) do
    lookback = elem(rates, 2)

    Stream.concat([nil], anchors)
    |> Stream.chunk_every(3, 1, :discard)
    |> Enum.reduce(%{}, fn [prev, a, b], acc ->
      rows =
        case index do
          {:all, sites} ->
            classify(prev, a, b, scene, rates, tree, sites)

          buckets ->
            case buckets[floor(Epoch.to_seconds(a.epoch) / @bucket)] do
              nil -> []
              {local, sites} -> classify(prev, a, b, scene, rates, local, sites)
            end
        end

      rows
      |> Enum.reduce(acc, fn
        {{id, packed}, left, right, flag, _}, acc when flag in [1, 3] ->
          start = if flag == 1, do: max(left, Epoch.to_seconds(a.epoch) + lookback), else: left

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

  # Each native chunk covers complete anchor cells. Stitch adjacent runs
  # before handing them to either admission or the event grid.
  def screen(source, {:packed, keys, rows, _}, count, parameters)
      when is_struct(source, Orbital.Astro.Trajectory) do
    params = pack(parameters)

    chunks =
      Enum.reduce_while(0..(count - 2)//128, {[], %{}, %{}}, fn first, {levels, hits, certs} ->
        case Native.KernelV9.screen(Orbital.Astro.Trajectory.handle(source), params, rows, first) do
          nil -> {:halt, nil}
          {data, h, c} -> {:cont, {[data | levels], collect(h, hits), collect(c, certs)}}
        end
      end)

    if chunks do
      {levels, hits, certs} = chunks
      data = levels |> Enum.reverse() |> IO.iodata_to_binary()
      coarse = for <<r::binary-size(81), _::binary-size(324) <- data>>, do: level(r)

      finer =
        for <<_::binary-size(81), four::binary-size(324) <- data>>,
            <<r::binary-size(81) <- four>>, do: level(r)

      rotating = for {a, b, {center, d, _, _, _}} <- coarse, do: {a, b, center, d}
      visible = Map.new(hits, fn {i, spans} -> {elem(elem(keys, i), 0), Enum.reverse(spans)} end)

      proofs =
        Map.new(certs, fn {i, spans} ->
          {_, id, packed} = elem(keys, i)
          {id, {packed, Enum.reverse(spans)}}
        end)

      {rotating, visible, [List.to_tuple(coarse), List.to_tuple(finer)], proofs}
    end
  end

  def screen(_, _, _, _), do: nil

  defp level(
         <<a::float, b::float, x::float, y::float, z::float, d::float, sx::float, sy::float,
           sz::float, motion::float, shadow>>
       ),
       do: {a, b, {{x, y, z}, d, {sx, sy, sz}, motion, shadow == 1}}

  defp collect(<<>>, acc), do: acc

  defp collect(<<i::32, a::float, b::float, tail::binary>>, acc) do
    spans =
      case acc do
        %{^i => [{first, ^a} | rest]} -> [{first, b} | rest]
        %{^i => spans} -> [{a, b} | spans]
        _ -> [{a, b}]
      end

    collect(tail, Map.put(acc, i, spans))
  end

  def classify(prev, a, b, scene, {omega, rate, l}, tree, by_site) do
    radius = scene.body.equatorial_radius_km
    accel = scene.body.mu_km3_s2 / (radius * radius) * (1 + 6 * abs(scene.body.j2))
    classify(prev, a, b, scene, {omega, rate, l, accel}, tree, by_site)
  end

  def classify(prev, a, b, scene, {omega, rate, l, accel}, tree, by_site) do
    t = Epoch.to_seconds(a.epoch)
    h = Epoch.to_seconds(b.epoch) - t

    radius = scene.body.equatorial_radius_km

    {:ok, env} =
      scene.environment_provider.at(Epoch.add(a.epoch, h / 2), scene.environment_config)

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
        SiteIndex.intervals(tree, [{t, t + h, fixed, reach}]) |> Map.keys()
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
    h = Epoch.to_seconds(anchor.epoch) - Epoch.to_seconds(prev.epoch)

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
    {{ux, uy, uz}, {gx, gy, gz}, _} = s.prepared_site

    pack([
      ux,
      uy,
      uz,
      2000 * :math.tan(radians(s.solar_angle / 2)),
      :math.sin(radians(max(s.min_elevation, s.solar_angle / 2))),
      :math.sin(radians(s.max_sun_elevation)),
      :math.cos(radians(s.max_incidence)),
      s.dimension,
      s.max_rate,
      gx,
      gy,
      gz
    ])
  end
end
