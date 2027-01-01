defmodule Orbital.Estimation.MeasurementTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{EarthOrientation.Timeline, Environment.CR3BP, FrameTransform.Context}
  alias Orbital.Estimation.{FrozenMeasurement, GNSS, Station}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Matrix, StateVector, SurfaceSite}

  defp translated do
    t = Epoch.new!(0.0, :tdb)
    sys = %CR3BP{length_km: 400_000.0, time_s: 400_000.0}
    {:ok, policy} = Context.prepare(sys, [{:moon, :earth}], {t, t})
    state = StateVector.new!({1, 2, 3}, {4, 5, 6}, t, Frame.gcrf())
    fix = GNSS.pv(t, Frame.moon_icrf(), {1, 2, 3}, {4, 5, 6}, Matrix.identity(6))
    {fix, %{state: state, frame_policy: policy, time_options: []}}
  end

  test "historical translated basis added the offset once per column" do
    {fix, ctx} = translated()
    {:ok, m} = FrozenMeasurement.prepare(fix, ctx)
    assert m.observed == [8_400_001, 2, 3, 4, 26, 6]
    assert m.covariance != Matrix.identity(6)
  end

  test "origin changes translate a fix once and leave residuals and covariance linear" do
    {fix, ctx} = translated()
    {:ok, m} = GNSS.prepare(fix, ctx)
    assert m.observed == [400_001, 2, 3, 4, 6, 6]
    assert m.covariance == Matrix.identity(6)
    assert m.raw_transform == Matrix.identity(6)

    # Quarter turn of a circular Earth–Moon system. R maps (x,y,z) to
    # (y,-x,z), the Moon is stationary in rotating axes and omega_z = 1/2.
    t = Epoch.new!(:math.pi(), :tdb)
    sys = %CR3BP{length_km: 4.0, time_s: 2.0}
    {:ok, policy} = Context.prepare(sys, [{:moon, :earth}], {t, t})

    ctx = %{
      ctx
      | frame_policy: policy,
        state: %{ctx.state | frame: Frame.earth_moon_rotating(:moon), epoch: t}
    }

    {:ok, p} = GNSS.prepare(GNSS.position(t, Frame.gcrf(), {1, 2, 3}, Matrix.identity(3)), ctx)
    compare(p.observed, [-2, -1, 3])
    compare(p.covariance, List.flatten(Matrix.identity(3)))
    {:ok, pv} = GNSS.prepare(%{fix | epoch: t, frame: Frame.gcrf()}, ctx)
    compare(pv.observed, [-2, -1, 3, 4.5, -5, 6])

    jacobian = [
      [0, 1, 0, 0, 0, 0],
      [-1, 0, 0, 0, 0, 0],
      [0, 0, 1, 0, 0, 0],
      [-0.5, 0, 0, 0, 1, 0],
      [0, -0.5, 0, -1, 0, 0],
      [0, 0, 0, 0, 0, 1]
    ]

    compare(pv.covariance, List.flatten(Matrix.multiply(jacobian, Matrix.transpose(jacobian))))
    compare(Matrix.multiply(pv.raw_transform, jacobian), List.flatten(Matrix.identity(6)))
  end

  defp numbers(words) do
    for word <- words do
      <<x::float-64>> = Base.decode16!(word)
      x
    end
  end

  defp compare(values, expected) do
    actual = List.flatten(values)
    assert length(actual) == length(expected)
    for {a, b} <- Enum.zip(actual, expected), do: assert_in_delta(a, b, 2.0e-11 * max(1, abs(b)))
  end

  test "prepared low orbit fit rows and correlated terrestrial fixes" do
    lines = File.stream!("test/fixtures/measurement_arc.txt") |> Enum.map(&String.split/1)
    t0 = Epoch.new!(830_000_000.0, :utc)
    epoch = fn s -> Epoch.add(t0, String.to_integer(s)) end

    states =
      for ["state", at | words] <- lines, into: %{} do
        [x, y, z, u, v, w | _] = numbers(words)
        t = epoch.(at)
        {t, StateVector.new!({x, y, z}, {u, v, w}, t, Frame.earth_inertial_j2000())}
      end

    ctx = %{
      state: states[epoch.("20")],
      frame_policy: Timeline.nominal(),
      time_options: [],
      central_body: CentralBody.earth()
    }

    sites = %{"station0" => {-3, -3}, "station1" => {1, 4}, "station2" => {4, 2}}
    rows = Enum.drop_while(lines, &(hd(&1) in ["state", "site"]))
    assert length(rows) == 22

    for [kind, enabled, start, stop, id | words] <- rows do
      t = epoch.(stop)

      if kind == "gnss_pv" do
        [x, y, z, u, v, w | rest] = numbers(words)
        {cov, expected} = Enum.split(rest, 36)
        fix = GNSS.pv(t, Frame.itrf(), {x, y, z}, {u, v, w}, Enum.chunk_every(cov, 6))
        {:ok, m} = GNSS.prepare(fix, ctx)

        assert :erlang.term_to_binary(m) ==
                 :erlang.term_to_binary(elem(FrozenMeasurement.prepare(fix, ctx), 1))

        compare([m.observed, m.covariance, m.raw_transform, m.raw_lower], expected)
      else
        {lat, lon} = Map.fetch!(sites, id)
        n = if kind == "azel", do: 2, else: 1
        {observed, rest} = Enum.split(numbers(words), n)
        {cov, expected} = Enum.split(rest, n * n)

        o =
          Station.new(
            String.to_existing_atom(kind),
            SurfaceSite.new!(id, lat, lon),
            t,
            observed,
            Enum.chunk_every(cov, n),
            enabled: enabled == "1",
            path: :two_way,
            scaling: :half,
            interval: 2
          )

        {:ok, m} = Station.prepare(o, ctx)
        assert hd(m.epochs) == epoch.(start)
        {:ok, e} = Station.evaluate(m, states, %{})

        assert :erlang.term_to_binary(e) ==
                 :erlang.term_to_binary(elem(FrozenMeasurement.evaluate(m, states, %{}), 1))

        compare([e.predicted, Enum.map(e.state_partials, &elem(&1, 1))], expected)
      end
    end
  end

  test "station exclusions and missing interval endpoints keep evaluation order" do
    t = Epoch.new!(830_000_000.0, :utc)
    frame = Frame.earth_inertial_j2000()
    st = StateVector.new!({7000.0, 0.0, 0.0}, {0.0, -0.0, 0.0}, t, frame)

    ctx = %{
      state: st,
      frame_policy: Timeline.nominal(),
      time_options: [],
      central_body: %{CentralBody.earth() | mu_km3_s2: 0.0}
    }

    site = SurfaceSite.new!(:site, 0, 0, minimum_elevation_deg: -90)

    make = fn kind, opts ->
      n = if kind in [:azel, :radec], do: 2, else: 1

      {:ok, m} =
        Station.prepare(
          Station.new(kind, site, t, List.duplicate(0, n), Matrix.identity(n), opts),
          ctx
        )

      m
    end

    plain = make.(:range, [])
    {_, sites, _} = plain.data
    s = sites[t]
    at = fn p -> %{st | position_km: p} end
    under = at.(Orbital.Foundation.Vector3.subtract(s.origin, s.up))
    high = SurfaceSite.new!(:high, 0, 0, minimum_elevation_deg: 89)

    {:ok, interval} =
      Station.prepare(Station.new(:integrated_rate, high, t, 0, [[1]], interval: 2), ctx)

    [start, _] = interval.epochs
    assert {:invalid, :below_mask} = Station.evaluate(interval, %{start => under}, %{})
    assert_raise KeyError, fn -> Station.evaluate(plain, %{}, %{}) end
    valid = make.(:integrated_rate, interval: 2)
    assert_raise KeyError, fn -> Station.evaluate(valid, %{start => st}, %{}) end

    for {m, x, why} <- [
          {plain, at.(s.origin), :coincident_station},
          {plain, %{st | velocity_km_s: {200_000.0, 0.0, 0.0}}, :light_time_not_converged},
          {make.(:radec, []), at.(Orbital.Foundation.Vector3.add(s.origin, {0.0, 0.0, 1.0})),
           :singular_angles},
          {make.(:azel, refraction: true),
           at.(Orbital.Foundation.Vector3.add(under.position_km, s.east)),
           :refraction_below_horizon},
          {make.(:range, atmosphere: %{dry_m: 2.3}),
           at.(Orbital.Foundation.Vector3.add(under.position_km, s.east)),
           :troposphere_below_horizon}
        ] do
      assert {:invalid, ^why} = FrozenMeasurement.evaluate(m, %{t => x}, %{})
      assert {:invalid, ^why} = Station.evaluate(m, %{t => x}, %{})
    end

    for pos <- [{0.0, 0.0, 0.0}, {1.0e200, 0.0, 0.0}] do
      for model <- [FrozenMeasurement, Station],
          do:
            assert_raise(ArithmeticError, fn -> model.evaluate(plain, %{t => at.(pos)}, %{}) end)
    end
  end

  test "fixes enforce the existing magnitude bound before frame selection" do
    {fix, ctx} = translated()

    for large <- [
          %{fix | value: [1.0e16, 2, 3, 4, 5, 6]},
          %{fix | covariance: Matrix.diagonal([2 ** 70, 1, 1, 1, 1, 1])}
        ],
        frame <- [fix.frame, ctx.state.frame] do
      input = %{large | frame: frame}
      assert {:error, :invalid_gnss_fix} = FrozenMeasurement.prepare(input, ctx)
      assert {:error, :invalid_gnss_fix} = GNSS.prepare(input, ctx)
    end
  end

  test "mixed GNSS preparation preserves errors, identity terms and callback order" do
    {_, ctx} = translated()
    t = Epoch.new!(830_000_000.0, :utc)
    fix = GNSS.position(t, Frame.itrf(), {7000, 0, 0}, Matrix.identity(3))
    same = %{fix | frame: Frame.gcrf()}
    bad = %{fix | covariance: Matrix.diagonal([1, 0, 1]), epoch: Epoch.add(t, 1)}

    ctx = %{
      ctx
      | state: %{ctx.state | epoch: t},
        frame_policy: fn epoch ->
          send(self(), {:epoch, epoch})
          Timeline.nominal()
        end
    }

    rows = [fix, same, nil, bad]

    assert [{:ok, m}, {:ok, identity}, {:error, :invalid_gnss_fix}, {:error, :invalid_covariance}] =
             GNSS.prepare_many(rows, ctx)

    assert identity.observed === [7000, 0, 0]
    assert_received {:epoch, ^t}
    assert_received {:epoch, other}
    assert other == bad.epoch
    refute_received {:epoch, _}
    assert {:ok, ^m} = FrozenMeasurement.prepare(fix, ctx)
  end

  test "half ties wrap away from zero in observed minus predicted residuals" do
    p = 2 * :math.pi()

    for period <- [p, 10.0] do
      m = %{periods: [period]}
      assert Orbital.Estimation.Measurement.difference(m, [period / 2], [0.0]) == [-period / 2]
      assert Orbital.Estimation.Measurement.difference(m, [0.0], [period / 2]) == [period / 2]
      [delta] = Orbital.Estimation.Measurement.difference(m, [0.01], [period - 0.01])
      assert_in_delta delta, 0.02, 1.0e-14
    end
  end

  test "station dispatch keeps radio inputs and integer states on the ground" do
    t = Epoch.new!(830_000_000.0, :utc)
    st = StateVector.new!({7000.0, 0.0, 0.0}, {0.0, 7.5, 0.0}, t, Frame.gcrf())

    ctx = %{
      state: st,
      frame_policy: Timeline.nominal(),
      time_options: [],
      central_body: CentralBody.earth()
    }

    site = SurfaceSite.new!(:site, 0, 0)

    for {kind, opts} <- [
          {:range, []},
          {:range, [uplink_hz: 2.0e9]},
          {:frequency, [uplink_hz: 2.0e9]},
          {:integrated_frequency, [interval: 2, uplink_hz: 2.0e9]},
          {:range, [ionosphere: %{downlink: {:stec, 20}}, carrier_hz: %{downlink: 2.0e9}]},
          {:range, [atmosphere: %{dry_m: 2 ** 1024}, enabled: false]}
        ] do
      o = Station.new(kind, site, t, 10, [[1]], opts)
      {:ok, %{data: {_, sites, _}} = m} = Station.prepare(o, ctx)
      states = Map.new(m.epochs, &{&1, st})
      assert Map.has_key?(sites[t], :packed) == (opts == [])

      if opts == [] do
        refute Station.Native.predict([t], o, sites, states) == :ground

        for x <- [7000, 2 ** 65 - 2049] do
          assert :ground =
                   Station.Native.predict([t], o, sites, %{
                     t => %{st | position_km: {x, 0.0, 0.0}}
                   })
        end
      else
        assert :ground = Station.Native.predict(m.epochs, o, sites, states)
      end
    end

    assert :malformed = Orbital.Estimation.Native.station_observation({:unknown, {}, nil, nil})
    assert [:malformed] = Orbital.Estimation.Native.gnss_batch([:unknown])

    assert_raise ArgumentError, fn ->
      Orbital.Estimation.Native.gnss_small(List.duplicate(nil, 17))
    end
  end
end
