defmodule Orbital.Estimation.TrackingReferenceTest do
  use ExUnit.Case, async: true
  alias Orbital.Estimation.Station
  alias Station.{Frequency, Geometry, Differential, Ionosphere}
  alias Orbital.Astro.EarthOrientation.{Series, Timeline}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, SurfaceSite}
  @root "../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_"
  @t Epoch.new!(Date.diff(~D[2024-04-12], ~D[2000-01-01]) * 86400, :utc)
  @rx SurfaceSite.new!(:rx, 32, -118, altitude_km: 0.3)
  @tx SurfaceSite.new!(:tx, 35, -113, altitude_km: 0.3)

  defp rows(kind) do
    for line <- File.stream!(@root <> "tracking_paths/reference.csv"),
        [^kind | fields] <- [String.split(String.trim(line), ",")] do
      Enum.map(fields, fn x ->
        {v, ""} = Float.parse(x)
        v
      end)
    end
  end

  test "single layer agrees with Orekit after removing its plasma coefficient rounding" do
    for [angle, mapping, delay] <- rows("iono") do
      {:ok, ion} = Ionosphere.prepare({:vtec, 50, {:single_layer, 450, 6371}}, @t, [])
      {i, _} = Ionosphere.delay(ion, :math.sin(angle), 0, 2.1e9, 0)
      assert_in_delta i * 1000 * 40.3 / 40.3082, delay, delay * 1.0e-12
      assert_in_delta i * 2.1e9 * 2.1e9 / (50 * 40.3082e13), mapping, mapping * 1.0e-12
    end
  end

  defp check(h, ref, factor) do
    assert length(h) == 6

    for {x, y} <- Enum.zip(h, ref),
        do: assert_in_delta(x, y * factor, abs(factor) * (2.0e-8 + abs(y) * 3.0e-6))
  end

  test "independent light times, path and carrier values and both endpoint Jacobians" do
    {:ok, series} =
      Series.parse(File.read!(@root <> "itrf_eop_mission_baseline/finals2000A.all"),
        column_set: :bulletin_b,
        subdaily: []
      )

    {:ok, policy} = Timeline.prepare(series, Epoch.add(@t, -1), Epoch.add(@t, 61))

    for {[n, flag], paths} <- Enum.group_by(rows("path"), &Enum.take(&1, 2)) do
      opts = [
        path: Enum.at([:downlink, :two_way, :three_way], round(n) - 1),
        tag: if(flag == 1, do: :transmit, else: :receive),
        transmitter: if(n == 3, do: @tx)
      ]

      table =
        Map.new(paths, fn [_, _, dt, up, down, l, x, y, z, u, v, w | h] ->
          t = Epoch.add(@t, dt)

          state =
            StateVector.new!(
              {x / 1000, y / 1000, z / 1000},
              {u / 1000, v / 1000, w / 1000},
              t,
              Frame.earth_inertial_j2000()
            )

          {t, {state, up, down, l, h}}
        end)

      states = Map.new(table, fn {t, {state, _, _, _, _}} -> {t, state} end)

      ctx = %{
        state: states[@t],
        frame_policy: policy,
        time_options: [],
        central_body: CentralBody.earth()
      }

      for {t, {st, up, down, l, h}} <- table do
        o = Station.new(:range, @rx, t, 0, [[1]], [scaling: if(n > 1, do: :round_trip)] ++ opts)
        {:ok, %{data: {_, sites, _}} = m} = Station.prepare(o, ctx)
        {:ok, legs} = Geometry.trace(st, sites[t], o.path, false)

        for {leg, time} <- Enum.zip(legs, [down, up]),
            do: assert_in_delta(Differential.value(leg.length) / 299_792.458, time, 2.0e-12)

        {:ok, r} = Station.evaluate(m, states, %{})
        assert_in_delta hd(r.predicted) * 1000, l, 0.0005
        [{_, [row]}] = r.state_partials
        check(row, h, 1)
      end

      for [^n, ^flag, slope, instant, mean, ha, hb] <- rows("carrier") do
        t0 = Epoch.add(@t, -1)
        {:ok, f} = Frequency.new([{t0, 7.2e9 - slope}], [{t0, slope}])
        radio = [uplink_hz: f, turnaround: if(n > 1, do: {880, 749})] ++ opts
        {:ok, m} = Station.prepare(Station.new(:frequency, @rx, @t, 0, [[1]], radio), ctx)
        {:ok, r} = Station.evaluate(m, states, %{})
        assert_in_delta hd(r.predicted), instant, 0.002

        for {ref, offset} <- [start: 0, middle: 30, end: 60] do
          o =
            Station.new(
              :integrated_frequency,
              @rx,
              Epoch.add(@t, offset),
              0,
              [[1]],
              [interval: 60, reference: ref] ++ radio
            )

          {:ok, m} = Station.prepare(o, ctx)
          {:ok, r} = Station.evaluate(m, states, %{})
          assert_in_delta hd(r.predicted), mean, 0.0001

          for {{t, [row]}, factor} <- Enum.zip(r.state_partials, [ha, hb]),
              do: check(row, elem(table[t], 4), factor * 1000)
        end
      end
    end
  end
end
