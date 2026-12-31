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
end
