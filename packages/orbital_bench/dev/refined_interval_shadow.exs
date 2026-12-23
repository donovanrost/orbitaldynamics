defmodule RefinedIntervalShadow do
  @moduledoc false
  alias Orbital.Foundation.CentralBody
  alias Orbital.MissionReference.{AnchorSampler, ReferenceMission, TrajectoryBlocks}

  alias Orbital.MissionReference.ReferenceResolution.{
    CoarseIllumination,
    NativeIntervals,
    SiteIndex
  }

  alias Orbital.Reflector.Models.Illumination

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
        {sample, _} = AnchorSampler.projectable!(p.assets, CentralBody.earth(), step, p.anchor_tables)
        tree = SiteIndex.new(p.requests)
        eph = p.context.environment_config.samples

        omega =
          eph
          |> Enum.chunk_every(2, 1, :discard)
          |> Enum.map(fn [a, b] ->
            abs(b.earth_rotation_angle_rad - a.earth_rotation_angle_rad) /
              (Orbital.Foundation.Epoch.to_seconds(b) - Orbital.Foundation.Epoch.to_seconds(a))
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
                NativeIntervals.classify(prev, a, b, p.context, {omega, rate, l}, tree, by_site)
              end)

            Enum.reduce(runs, add(acc, "index_pack_classify_unpack_us", us), fn {row, from, until,
                                                                                 flag, why},
                                                                                acc ->
              {q, _, session, wins} = row

              spans(q, from, until, Orbital.Foundation.Epoch.to_seconds(a.epoch) + l, flag)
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
      &SiteIndex.key(&1.subject),
      fn q ->
        true = q.model == Illumination

        {:ok, s, _} =
          Illumination.prepare(q, Map.fetch!(asset.capabilities, q.model), p.context)

        {q, NativeIntervals.pack_site(s), s, Map.get(windows, {asset.id, q.id}, [])}
      end
    )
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

      true ->
        verify_epochs([(a + b) / 2], kind, s, verify, acc)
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
end
