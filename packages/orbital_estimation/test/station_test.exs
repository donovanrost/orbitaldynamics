defmodule Orbital.Estimation.StationTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{EarthOrientation.Timeline, FrameTransform}
  alias Orbital.Estimation.Station
  alias Orbital.Foundation.Matrix
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, SurfaceSite}

  def context do
    epoch = Epoch.new!(830_000_000.25, :utc)
    frame = Frame.earth_inertial_j2000()
    policy = Timeline.nominal()
    {:ok, tr} = FrameTransform.prepare(Frame.itrf(), frame, epoch, policy)
    p = FrameTransform.position(tr, {6900, 1200, 500})
    v = FrameTransform.position(tr, {-1.0, 6.0, 3.0})

    %{
      state: StateVector.new!(p, v, epoch, frame),
      central_body: CentralBody.earth(),
      frame_policy: policy,
      time_options: []
    }
  end

  defp evaluate(m, states) do
    {:ok, e} = Station.evaluate(m, states, m.parameters)
    e
  end

  test "Cartesian Jacobians, scales, bias columns and independent interval endpoints" do
    ctx = context()
    site = SurfaceSite.new!(:equator, 0, 0)

    for atmosphere <- [nil, %{dry_m: 2.3, wet_m: 0.07}],
        path <- [:downlink, :two_way],
        k <- [:range, :range_rate, :azel, :radec, :integrated_rate] do
      n = if k in [:azel, :radec], do: 2, else: 1
      bs = Enum.map(1..n, &{&1, 0.1})

      o =
        Station.new(k, site, ctx.state.epoch, List.duplicate(0, n), Matrix.identity(n),
          path: path,
          scaling: if(path == :two_way, do: :half),
          atmosphere: atmosphere,
          refraction: atmosphere != nil,
          biases: bs,
          interval: 10.0
        )

      {:ok, m} = Station.prepare(o, ctx)
      states = Map.new(m.epochs, &{&1, %{ctx.state | epoch: &1}})
      result = evaluate(m, states)

      for {epoch, rows} <- result.state_partials,
          {row, i} <- Enum.with_index(rows),
          {partial, j} <- Enum.with_index(row) do
        h = if j < 3, do: 0.001, else: 0.0001
        field = if j < 3, do: :position_km, else: :velocity_km_s

        pred = fn delta ->
          perturbed =
            update_in(states, [Access.key!(epoch), Access.key!(field)], fn x ->
              put_elem(x, rem(j, 3), elem(x, rem(j, 3)) + delta)
            end)

          Enum.at(evaluate(m, perturbed).predicted, i)
        end

        assert_in_delta partial, (pred.(h) - pred.(-h)) / (2 * h), 1.0e-8 + abs(partial) * 3.0e-7
      end

      for id <- 1..n do
        plus = Map.update!(m.parameters, id, &(&1 + 0.01))
        minus = Map.update!(m.parameters, id, &(&1 - 0.01))
        {:ok, p} = Station.evaluate(m, states, plus)
        {:ok, q} = Station.evaluate(m, states, minus)

        for {dy, col} <-
              Enum.zip(Matrix.sub(p.predicted, q.predicted), result.parameter_partials[id]) do
          assert_in_delta dy / 0.02, col, 1.0e-9
        end
      end
    end
  end

  test "physical rate differentiates both vacuum and changing slant delays" do
    ctx = context()
    site = SurfaceSite.new!(:station, 0, 0)
    st = ctx.state
    t = st.epoch
    series = [{Epoch.add(t, -10), 0.1}, {Epoch.add(t, 10), 0.2}]
    motion = Station.Geometry.motion(st.position_km, st.velocity_km_s, ctx.central_body)

    for path <- [:downlink, :two_way], atm <- [nil, %{pressure_hpa: 1013.25, wet_m: series}] do
      prediction = fn k, dt ->
        {p, v} = Station.Geometry.shift(motion, dt)
        epoch = Epoch.add(t, dt)
        state = %{st | position_km: p, velocity_km_s: v, epoch: epoch}

        o =
          Station.new(k, site, epoch, 0, [[1]],
            path: path,
            scaling: if(path == :two_way, do: :round_trip),
            atmosphere: atm
          )

        {:ok, m} = Station.prepare(o, ctx)
        hd(evaluate(m, %{epoch => state}).predicted)
      end

      # A symmetric four-point stencil suppresses curvature on this short LEO pass.
      fd =
        (8 * (prediction.(:range, 0.5) - prediction.(:range, -0.5)) -
           (prediction.(:range, 1.0) - prediction.(:range, -1.0))) / 6

      assert_in_delta prediction.(:range_rate, 0), fd, 1.5e-7
    end
  end

  test "Davis zenith value, knot slope and table coverage" do
    ctx = context()
    t = ctx.state.epoch
    site = SurfaceSite.new!(:station, 45, 0)
    assert {:ok, a} = Station.Atmosphere.prepare(%{pressure_hpa: 1000}, site, t, [])
    {zenith, _} = Station.Atmosphere.delay(a, 1, 0)
    assert_in_delta zenith * 1000, 2.2768, 1.0e-12
    wet = [{Epoch.add(t, -5), 0.1}, {t, 0.2}, {Epoch.add(t, 5), 0.5}]
    {:ok, a} = Station.Atmosphere.prepare(%{wet_m: wet}, site, t, [])
    {val, rate} = Station.Atmosphere.delay(a, 1, 0)
    assert_in_delta val * 1000, 0.2, 1.0e-12
    assert_in_delta rate * 1000, 0.06, 1.0e-12

    assert {:error, :no_troposphere_coverage} =
             Station.Atmosphere.prepare(%{wet_m: wet}, site, Epoch.add(t, 6), [])
  end

  test "ambiguities, masks, invalid spans and rank-deficient station fits" do
    ctx = context()
    site = Station.site_from_itrf(:equator, {6378.137, 0, 0})
    t = ctx.state.epoch
    states = %{t => ctx.state}
    o = Station.new(:range, site, t, 0, [[1]], modulus: 10)
    {:ok, m} = Station.prepare(o, ctx)
    y = hd(evaluate(m, states).predicted)
    {:ok, m} = Station.prepare(%{o | observed: [y + 20.25]}, ctx)

    assert_in_delta hd(
                      Orbital.Estimation.Measurement.difference(
                        m,
                        m.observed,
                        evaluate(m, states).predicted
                      )
                    ),
                    0.25,
                    1.0e-12

    {:ok, hidden} = Station.prepare(%{o | site: %{site | minimum_elevation_deg: 89}}, ctx)
    assert {:invalid, :below_mask} = Station.evaluate(hidden, states, %{})

    assert {:ok, %{epochs: [first, last]}} =
             Station.prepare(%{o | kind: :integrated_rate, interval: 1.0e-15}, ctx)

    assert Orbital.Foundation.Epoch.diff_exact(last, first) == {0, 1}

    assert {:error, :collapsed_interval} =
             Station.prepare(%{o | kind: :integrated_rate, interval: 1.0e-16}, ctx)

    assert {:error, :mismatched_reference_frame} =
             Station.prepare(%{o | kind: :radec, reference_frame: Frame.gcrf()}, ctx)

    scenario =
      Orbital.Astro.Scenario.new!(
        :station,
        Orbital.Foundation.Spacecraft.new!(:sat, 100),
        ctx.state,
        duration_s: 10,
        output_step_s: 1
      )

    fit = fn obs ->
      Orbital.Estimation.estimate(
        scenario,
        [{Orbital.Astro.Propagators.Numerical.Gravity, []}],
        [obs],
        frame_policy: ctx.frame_policy
      )
    end

    assert {:error, :rank_deficient} = fit.(o)
    assert {:error, :epoch_after_measurement} = fit.(%{o | kind: :integrated_rate, interval: 1})

    assert {:error, :outside_arc} =
             fit.(%{o | kind: :integrated_rate, interval: 11, reference: :start})
  end
end
