defmodule RefinedIntervalShadow do
  @moduledoc false
  alias Orbital.Foundation.{CentralBody, Epoch, Vector3}
  alias Orbital.MissionReference.{J2Sampler, ReferenceMission, TrajectoryBlocks}
  alias Orbital.MissionReference.ReferenceResolution.{CoarseIllumination, SiteIndex}
  alias Orbital.Reflector.Models.Illumination
  alias Illumination.Native

  @reasons ~w(enclosure elevation daylight shadow incidence footprint mirror_size irradiance tracking)
  def run(mission, study, step, report) do
    cfg = %{
      mission
      | "sample_step_s" => step,
        "max_step_s" => study["resolution_level"]["max_step_s"]
    }

    windows = Enum.group_by(report["opportunities"], &{&1["asset_id"], &1["request_id"]})
    t0 = System.monotonic_time(:millisecond)

    stats =
      TrajectoryBlocks.with_store(fn dir ->
        p = ReferenceMission.prepare_anchors!(cfg, dir, :bounded)
        {sample, _} = J2Sampler.projectable!(p.assets, CentralBody.earth(), step, p.anchor_tables)
        tree = SiteIndex.new(p.requests)
        eph = p.context.environment_config.samples

        omega =
          eph
          |> Enum.chunk_every(2, 1, :discard)
          |> Enum.map(fn [a, b] ->
            abs(b.earth_rotation_angle_rad - a.earth_rotation_angle_rad) /
              (b.seconds_since_j2000 - a.seconds_since_j2000)
          end)
          |> Enum.max()

        rate = CoarseIllumination.sun_rate(eph)
        l = study["refinement"]["tracking_lookback_s"]
        dense? = length(p.requests) <= 100 && cfg["duration_s"] <= 7200

        Enum.reduce(p.assets, %{}, fn asset, totals ->
          by_site = prepare_sites(p, asset, windows)

          verify = fn epoch, session ->
            {:ok, now} = sample.(asset, epoch)

            prior =
              case sample.(asset, epoch - l) do
                {:ok, state} -> state
                {:error, :state_sampler_outside_coverage} -> nil
              end

            {:ok, row} = Illumination.evaluate_raw(now, prior, session)
            Enum.all?(row.checks, & &1["passed"])
          end

          Stream.concat([nil], TrajectoryBlocks.states(p.anchor_tables[asset.id]))
          |> Stream.chunk_every(3, 1, :discard)
          |> Enum.reduce(totals, fn [prev, a, b], acc ->
            {us, runs} =
              :timer.tc(fn ->
                classify(prev, a, b, p.context, {omega, rate, l}, tree, by_site)
              end)

            Enum.reduce(runs, add(acc, "index_pack_classify_unpack_us", us), fn {row, from, until,
                                                                                 flag, why},
                                                                                acc ->
              {q, session, _, wins} = row

              spans(q, from, until, a.epoch.seconds_since_j2000 + l, flag)
              |> Enum.reduce(acc, fn span, acc ->
                audit(span, why, wins, session, verify, dense?, acc)
              end)
            end)
          end)
        end)
      end)

    total = Enum.sum(for w <- report["opportunities"], do: w["ends_at_s"] - w["starts_at_s"])

    indexed =
      Enum.sum(
        for k <- ~w(interior unresolved tracking_prefix excluded),
            do: Map.get(stats, k <> "_window_s", 0)
      )

    Map.merge(stats, %{
      "uncovered_window_s" => total - indexed,
      "shadow_ms" => System.monotonic_time(:millisecond) - t0
    })
  end

  defp prepare_sites(p, asset, windows) do
    Enum.group_by(
      p.requests,
      &{&1.subject.latitude_deg, &1.subject.longitude_deg},
      fn q ->
        true = q.model == Illumination and q.subject.altitude_km == 0

        {:ok, s, _} =
          Illumination.prepare(q, Map.fetch!(asset.capabilities, q.model), p.context)

        {q, s, pack_site(s), Map.get(windows, {asset.id, q.id}, [])}
      end
    )
  end

  defp classify(prev, a, b, scene, {omega, rate, l}, tree, by_site) do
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
        Tuple.to_list(a.position_km) ++
          Tuple.to_list(a.velocity_km_s) ++
          Tuple.to_list(b.position_km) ++
          Tuple.to_list(sun) ++
          [env.rotation_angle_rad, h, omega, rate, accel, radius, l, history]
      )

    center = Vector3.add(a.position_km, Vector3.scale(a.velocity_km_s, h / 2))
    {x, y, z} = center
    sn = :math.sin(env.rotation_angle_rad)
    cs = :math.cos(env.rotation_angle_rad)
    fixed = {cs * x + sn * y, -sn * x + cs * y, z}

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

    rows = Enum.flat_map(candidates, &Map.fetch!(by_site, &1))

    flags =
      Native.classify_interval(block, IO.iodata_to_binary(Enum.map(rows, &elem(&1, 2))))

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

  defp spans(q, t, stop, history_start, flag) do
    left = max(q.starts_at_s, t)
    right = min(q.ends_at_s, stop)

    if right > left do
      case flag do
        0 ->
          [{:excluded, left, right}]

        1 ->
          [
            {:tracking_prefix, left, min(right, history_start)},
            {:interior, max(left, history_start), right}
          ]

        2 ->
          [{:unresolved, left, right}]

        3 ->
          [{:interior, left, right}]
      end
    else
      []
    end
  end

  defp audit({_, a, b}, _, _, _, _, _, acc) when a >= b, do: acc

  defp audit({kind, a, b}, why, wins, s, verify, dense?, acc) do
    covered =
      Enum.sum(
        for w <- wins,
            do: max(0, min(b, w["ends_at_s"]) - max(a, w["starts_at_s"]))
      )

    acc = acc |> add("#{kind}_pair_s", b - a) |> add("#{kind}_window_s", covered)

    acc =
      if kind == :unresolved,
        do: add(acc, "uncertain_" <> Enum.at(@reasons, why), b - a),
        else: acc

    cond do
      kind not in [:excluded, :interior] ->
        acc

      dense? or (kind == :interior && covered < b - a - 1.0e-6) ->
        epochs = [a, b | for(i <- 1..ceil(b - a)//1, a + i < b, do: a + i)]
        verify_epochs(epochs, kind, s, verify, acc)

      kind == :interior ->
        verify_epochs([(a + b) / 2], kind, s, verify, acc)

      true ->
        acc
    end
  end

  defp verify_epochs(epochs, kind, session, verify, stats) do
    Enum.reduce(epochs, stats, fn epoch, acc ->
      passed = verify.(epoch, session)

      acc
      |> add("scalar_checks", 1)
      |> add("scalar_disagreements", if(passed == (kind == :interior), do: 0, else: 1))
    end)
  end

  defp add(map, k, n), do: Map.update(map, k, n, &(&1 + n))
  defp pack(values), do: for(x <- values, into: <<>>, do: <<x::float-64>>)
  defp radians(x), do: x * :math.pi() / 180

  defp pack_site(s) do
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
