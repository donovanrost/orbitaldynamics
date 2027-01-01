defmodule Orbital.Estimation.StationMotionTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{EarthOrientation.Timeline, FrameTransform, Scenario, StationMotion}
  alias Orbital.Astro.StationMotion.{BLQ, Site}
  alias Orbital.Estimation.{Station, Problem}
  alias Orbital.Estimation.Station.Geometry

  alias Orbital.Foundation.{
    Epoch,
    Frame,
    CentralBody,
    StateVector,
    SurfaceSite,
    Spacecraft,
    Matrix
  }

  alias Orbital.Foundation.Vector3, as: V

  setup do
    t = Epoch.new!(830_000_000.25, :utc)
    frame = Frame.earth_inertial_j2000()
    {:ok, tl} = Timeline.prepare(:nominal, Epoch.add(t, -20), Epoch.add(t, 20))
    {:ok, tr} = FrameTransform.prepare(Frame.itrf(), frame, t, tl)
    r = FrameTransform.position(tr, {6900, 1200, 500})
    v = FrameTransform.position(tr, {-1.0, 6.0, 3.0})
    state = StateVector.new!(r, v, t, frame)

    {:ok, blocks} =
      BLQ.parse(File.read!("../orbital_astro/test/fixtures/station_motion/hardisp.blq"))

    site =
      Site.new!(:test, {6378.137, 0, 0},
        velocity_m_year: {0.012, -0.021, 0.003},
        reference_epoch: Epoch.add(t, -31_557_600),
        blq: blocks["REYKJAVIK"]
      )

    ctx = %{
      state: state,
      central_body: CentralBody.earth(),
      frame_policy: tl,
      time_options: [],
      station_motion: %{models: [:plate, :ocean]}
    }

    %{ctx: ctx, site: site, t: t}
  end

  test "prepared station predictions and both Cartesian blocks match the ground model bitwise",
       %{ctx: ctx, site: moving, t: t} do
    fixed = SurfaceSite.new!(:equator, 0, 0)
    weather = %{dry_m: 2.3, wet_m: [{Epoch.add(t, -15), 0.1}, {Epoch.add(t, 15), 0.15}]}

    for site <- [fixed, moving],
        kind <- [:range, :range_rate, :integrated_rate, :azel, :radec],
        tag <- if(kind in [:azel, :radec], do: [:receive], else: [:receive, :transmit]),
        path <- [:downlink, :two_way, :three_way],
        ref <- if(kind == :integrated_rate, do: [:start, :middle, :end], else: [:end]),
        atm <- [nil, weather],
        tx_atm <- if(path == :three_way, do: [nil, weather], else: [nil]),
        refract <- if(kind == :azel, do: [false, true], else: [atm != nil]) do
      n = if kind in [:azel, :radec], do: 2, else: 1
      tx = if path == :three_way, do: SurfaceSite.new!(:other, 1, 1)

      o =
        Station.new(kind, site, t, List.duplicate(0, n), Matrix.identity(n),
          path: path,
          tag: tag,
          transmitter: tx,
          scaling: if(path != :downlink, do: :half),
          reference: ref,
          interval: 2,
          atmosphere: atm,
          transmit_atmosphere: tx_atm,
          refraction: refract,
          biases: Enum.map(1..n, &{&1, 0.01})
        )

      {:ok, m} = Station.prepare(o, ctx)
      states = Map.new(m.epochs, &{&1, %{ctx.state | epoch: &1}})
      expected = Orbital.Estimation.FrozenMeasurement.evaluate(m, states, m.parameters)
      actual = Station.evaluate(m, states, m.parameters)
      assert {:ok, _} = expected

      assert :erlang.term_to_binary(actual) == :erlang.term_to_binary(expected),
             inspect({site.id, kind, path, tag, ref, atm, tx_atm, refract, actual, expected})
    end
  end

  defp obs(k, site, t, path) do
    n = if k in [:azel, :radec], do: 2, else: 1

    Station.new(k, site, t, List.duplicate(0, n), Matrix.identity(n),
      path: path,
      scaling: if(path == :two_way, do: :half),
      interval: 2
    )
  end

  defp predict(o, ctx) do
    {:ok, m} = Station.prepare(o, ctx)
    state = ctx.state
    motion = Geometry.motion(state.position_km, state.velocity_km_s, ctx.central_body)

    states =
      Map.new(m.epochs, fn t ->
        {r, v} = Geometry.shift(motion, Epoch.diff(t, state.epoch))
        {t, %{state | position_km: r, velocity_km_s: v, epoch: t}}
      end)

    {:ok, result} = Station.evaluate(m, states, %{})
    result.predicted
  end

  test "both legs carry coordinate drift, interval endpoints and angles", %{
    ctx: ctx,
    site: site,
    t: t
  } do
    fixed = %{ctx | station_motion: nil}

    for path <- [:downlink, :two_way] do
      delta = fn kind, h ->
        o = obs(kind, site, Epoch.add(t, h), path)
        hd(predict(o, ctx)) - hd(predict(o, fixed))
      end

      [a, b, c, d] = for h <- [-2, -1, 1, 2], do: delta.(:range, h)
      assert_in_delta delta.(:range_rate, 0), (a - 8 * b + 8 * c - d) / 12, 1.0e-10
      assert_in_delta delta.(:integrated_rate, 0), (delta.(:range, 0) - a) / 2, 1.0e-12

      for kind <- [:azel, :radec] do
        o = obs(kind, site, t, path)

        assert Enum.zip_with(predict(o, ctx), predict(o, fixed), &abs(&1 - &2)) |> Enum.max() >
                 1.0e-10
      end
    end

    [{:ok, s}] =
      StationMotion.evaluate(ctx.station_motion, [{site, t}], %{
        frame_policy: ctx.frame_policy,
        frame: ctx.state.frame
      })

    ray =
      V.subtract(ctx.state.position_km, FrameTransform.position(s.transform, site.position_km))

    dr = FrameTransform.position(s.transform, V.scale(s.displacement_m, 0.001))
    o = obs(:range, site, t, :downlink)

    assert_in_delta hd(predict(o, ctx)) - hd(predict(o, fixed)),
                    -V.dot(dr, ray) / V.norm(ray),
                    1.0e-9
  end

  test "moving three-way links preserve carrier identities, phase sign and mapping rates", %{
    ctx: ctx,
    site: rx,
    t: t
  } do
    tx =
      Site.new!(:tx, {6350, 500, 200},
        velocity_m_year: {0.1, 0.2, 0.1},
        reference_epoch: Epoch.add(t, -31_557_600),
        blq: rx.blq
      )

    ion = %{
      uplink:
        {:vtec, [{Epoch.add(t, -5), 45}, {Epoch.add(t, 5), 55}], {:single_layer, 450, 6371}},
      downlink: {:stec, 50}
    }

    for tag <- [:receive, :transmit] do
      value = fn kind, h, extra ->
        opts = [
          tag: tag,
          path: :three_way,
          transmitter: tx,
          turnaround: {2, 1},
          scaling: if(kind not in [:frequency, :integrated_frequency], do: :round_trip),
          interval: 2,
          uplink_hz: 2.1e9
        ]

        o = Station.new(kind, rx, Epoch.add(t, h), 0, [[1]], Keyword.merge(opts, extra))
        hd(predict(o, ctx))
      end

      delta = fn k, h -> value.(k, h, ionosphere: ion) - value.(k, h, []) end
      assert delta.(:range, 0) > 0

      assert_in_delta delta.(:range_rate, 0),
                      -(delta.(:range, 0.01) - delta.(:range, -0.01)) / 0.02,
                      1.0e-9

      assert_in_delta delta.(:integrated_rate, 0),
                      -(delta.(:range, 0) - delta.(:range, -2)) / 2,
                      1.0e-10

      for ref <- [:start, :middle, :end],
          {rate, freq} <- [integrated_rate: :integrated_frequency, range_rate: :frequency] do
        opts = [ionosphere: ion, reference: ref]
        r = value.(rate, 0, opts) / 299_792.458
        factor = if tag == :receive, do: 1 - r, else: 1 / (1 + r)
        assert_in_delta value.(freq, 0, opts), 4.2e9 * factor, 2.0e-6
      end

      stec = fn f ->
        value.(:range, 0,
          uplink_hz: f,
          ionosphere: %{uplink: {:stec, 100}, downlink: {:stec, 100}}
        ) - value.(:range, 0, [])
      end

      assert_in_delta stec.(2.1e9), 16 * stec.(8.4e9), 1.0e-11
      assert_in_delta stec.(2.1e9), 1.25 * 40.3082e13 * 100 / 2.1e9 / 2.1e9, 1.0e-12
    end
  end

  test "ramp integral agrees with Simpson quadrature on a short receive window", %{
    ctx: ctx,
    t: t,
    site: site
  } do
    {:ok, profile} =
      Station.Frequency.new([{Epoch.add(t, -5), 7.2e9}], [{Epoch.add(t, -5), 1000}])

    opts = [
      path: :two_way,
      turnaround: {880, 749},
      uplink_hz: profile,
      interval: 4,
      reference: :middle
    ]

    eval = fn k, h -> hd(predict(Station.new(k, site, Epoch.add(t, h), 0, [[1]], opts), ctx)) end

    mean =
      Enum.sum(
        for i <- -8..8 do
          weight =
            cond do
              abs(i) == 8 -> 1
              rem(i, 2) == 0 -> 2
              true -> 4
            end

          weight * eval.(:frequency, i / 4)
        end
      ) / 48

    assert_in_delta eval.(:integrated_frequency, 0), mean, 0.0001
  end

  test "two-way derivatives include the moving transmit point", %{ctx: ctx, site: site, t: t} do
    tx =
      Site.new!(:tx, {6350, 500, 200},
        velocity_m_year: {0.1, 0.2, 0.1},
        reference_epoch: Epoch.add(t, -31_557_600),
        blq: site.blq
      )

    for k <- [:range, :range_rate],
        {path, transmitter, tag} <- [
          {:two_way, nil, :receive},
          {:three_way, tx, :receive},
          {:three_way, tx, :transmit}
        ] do
      o = %{obs(k, site, t, :two_way) | path: path, transmitter: transmitter, tag: tag}
      {:ok, m} = Station.prepare(o, ctx)

      eval = fn state ->
        {:ok, r} = Station.evaluate(m, %{t => state}, %{})
        r
      end

      [{^t, [row]}] = eval.(ctx.state).state_partials

      for {partial, i} <- Enum.with_index(row) do
        field = if i < 3, do: :position_km, else: :velocity_km_s

        f = fn h ->
          state =
            Map.update!(ctx.state, field, fn v ->
              put_elem(v, rem(i, 3), elem(v, rem(i, 3)) + h)
            end)

          hd(eval.(state).predicted)
        end

        assert_in_delta partial, (f.(0.001) - f.(-0.001)) / 0.002, 1.0e-8
      end
    end
  end

  test "fixed preparation is identical and sparse batches share transforms", %{
    ctx: ctx,
    site: site,
    t: t
  } do
    fixed = SurfaceSite.new!(:fixed, 0, 0)

    inputs =
      for k <- [:range, :range_rate, :integrated_rate, :azel, :radec],
          do: obs(k, fixed, t, :two_way)

    assert Station.prepare_many(inputs, ctx) === Enum.map(inputs, &Station.prepare(&1, ctx))

    callback = fn time ->
      send(self(), {:sample, time})
      ctx.frame_policy
    end

    results =
      Station.prepare_many([obs(:range, site, t, :downlink) | inputs], %{
        ctx
        | frame_policy: callback
      })

    assert Enum.all?(results, &match?({:ok, _}, &1))
    assert_received {:sample, ^t}
    assert_received {:sample, _}
    refute_received {:sample, _}
  end

  test "problem records station data and preserves global error indices", %{
    ctx: ctx,
    site: site,
    t: t
  } do
    s =
      Scenario.new!(:test, Spacecraft.new!(:sat, 100), ctx.state,
        duration_s: 10,
        output_step_s: 1
      )

    opts = [station_motion: ctx.station_motion, frame_policy: ctx.frame_policy]
    o = obs(:range, site, t, :downlink)
    bad = %{o | site: %{site | blq: nil}}

    assert {:error, {:measurement, 2, :blq_required}} =
             Problem.prepare(s, [], [o, {Station, o}, bad], opts)

    assert {:error, {:measurement, 1, :invalid_model}} =
             Problem.prepare(s, [], [o, :invalid, bad], opts)

    {:ok, p} = Problem.prepare(s, [], [o, o], opts)

    assert %{
             station_motion: %{
               sites: [%{blq: %{cmc: :unknown, sha256: hash}}],
               models: %{ocean: :hardisp_342_j2000}
             }
           } = Problem.configuration(p, [])

    assert byte_size(hash) == 64
  end
end
