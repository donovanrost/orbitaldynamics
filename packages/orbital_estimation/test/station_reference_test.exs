defmodule Orbital.Estimation.StationReferenceTest do
  use ExUnit.Case, async: true
  alias Orbital.Estimation.Station
  alias Orbital.Foundation.Matrix
  alias Orbital.Estimation.Station.Atmosphere
  alias Orbital.Astro.EarthOrientation.{Series, Timeline}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, SurfaceSite}
  @root "../orbital_evidence/priv/validation/external_truth"
  @day Date.diff(~D[2024-04-12], ~D[2000-01-01]) * 86400

  defp state(pv, epoch) do
    [x, y, z, vx, vy, vz] = Enum.map(pv, &(&1 / 1000))
    StateVector.new!({x, y, z}, {vx, vy, vz}, epoch, Frame.earth_inertial_j2000())
  end

  defp observe(ctx, site, kind, states, opts) do
    n = if kind in [:azel, :radec], do: 2, else: 1
    o = Station.new(kind, site, ctx.state.epoch, List.duplicate(0, n), Matrix.identity(n), opts)
    {:ok, m} = Station.prepare(o, ctx)
    {:ok, result} = Station.evaluate(m, states, %{})
    result
  end

  defp check_jacobian(row, h, unit, abs_floor) do
    for {x, y} <- Enum.zip(row, h) do
      ref = y * unit
      assert_in_delta x, ref, abs_floor + abs(ref) * 3.0e-6
    end
  end

  test "receive-epoch observables and Jacobians against Orekit" do
    t = Epoch.new!(@day * 1.0, :utc)
    start = Epoch.add(t, -2)

    {:ok, series} =
      Series.parse(File.read!("#{@root}/orekit_13_1_7_itrf_eop_mission_baseline/finals2000A.all"),
        column_set: :bulletin_b,
        subdaily: []
      )

    {:ok, policy} = Timeline.prepare(series, Epoch.add(t, -5), Epoch.add(t, 5))

    rows =
      File.read!("#{@root}/orekit_13_1_7_station_measurements/reference.csv")
      |> String.split("\n", trim: true)
      |> tl()
      |> Enum.map(fn line ->
        [k | fields] = String.split(line, ",")

        [lat, lon, height | rest] =
          Enum.map(fields, fn f ->
            {v, ""} = Float.parse(f)
            v
          end)

        {pv, [value | h]} = Enum.split(rest, 6)
        {{lat, lon, height}, k, {pv, value, h}}
      end)

    for {{lat, lon, height}, rs} <- Enum.group_by(rows, &elem(&1, 0)) do
      table = Map.new(rs, fn {_, k, v} -> {k, v} end)
      {pv, _, _} = table["azel0"]
      {pv0, _, _} = table["startPV"]
      st = state(pv, t)
      states = %{t => st, start => state(pv0, start)}
      site = SurfaceSite.new!("ref", lat, lon, altitude_km: height / 1000)

      ctx = %{
        state: st,
        frame_policy: policy,
        time_options: [],
        central_body: CentralBody.earth()
      }

      for kind <- [:azel, :radec] do
        r = observe(ctx, site, kind, states, [])
        [{_, h}] = r.state_partials

        for i <- 0..1 do
          {_, val, deriv} = table["#{kind}#{i}"]
          delta = Enum.at(r.predicted, i) - val
          assert_in_delta delta - 2 * :math.pi() * round(delta / (2 * :math.pi())), 0, 1.75e-8
          check_jacobian(Enum.at(h, i), deriv, 1000, 2.0e-9)
        end
      end

      [_, e] = observe(ctx, site, :azel, states, refraction: true).predicted
      # ITU-R P.834-9 equations (13) and (14), evaluated in degrees and kilometres.
      rad = :math.pi() / 180
      theta = elem(table["azel1"], 1) / rad
      h = height / 1000

      bending =
        1 /
          (1.728 + 0.5411 * theta + 0.03723 * theta ** 2 +
             h * (0.1815 + 0.06272 * theta + 0.01380 * theta ** 2) +
             h ** 2 * (0.01727 + 0.008288 * theta))

      assert_in_delta e, (theta + bending) * rad, 1.75e-8

      if System.get_env("OD_METRICS"),
        do:
          IO.inspect((e - elem(table["apparent"], 1)) / rad,
            label: "P.834 minus Orekit elevation, degrees"
          )

      for {suffix, opts} <- [{"1", []}, {"2", [path: :two_way, scaling: :half]}] do
        r = observe(ctx, site, :range, states, opts)
        [{_, [h]}] = r.state_partials
        {_, val, deriv} = table["range#{suffix}0"]
        assert_in_delta hd(r.predicted), val / 1000, 2.0e-6
        check_jacobian(h, deriv, 1, 2.0e-8)
        [rr] = observe(ctx, site, :range_rate, states, opts).predicted

        if System.get_env("OD_METRICS"),
          do:
            IO.inspect(
              {lat, suffix, (rr - elem(table["rate" <> suffix], 1) / 1000) * 1.0e6,
               rr * 1000 - elem(table["orekitRate" <> suffix <> "0"], 1),
               (hd(r.predicted) - val / 1000) * 1.0e6},
              label: "rate mm/s, Orekit rate difference m/s, range mm"
            )

        assert_in_delta rr, elem(table["rate" <> suffix], 1) / 1000, 5.0e-8

        [integrated] =
          observe(ctx, site, :integrated_rate, states, [interval: 2.0] ++ opts).predicted

        if System.get_env("OD_METRICS"),
          do:
            IO.inspect((integrated - elem(table["integrated" <> suffix], 1) / 1000) * 1.0e6,
              label: "integrated mm/s"
            )

        assert_in_delta integrated, elem(table["integrated" <> suffix], 1) / 1000, 5.0e-8

        [with_delay] =
          observe(ctx, site, :range, states, [atmosphere: %{dry_m: 2.3, wet_m: 0.12}] ++ opts).predicted

        assert_in_delta (with_delay - hd(r.predicted)) * 1000,
                        elem(table["delay" <> suffix], 1),
                        1.0e-5
      end

      geometric =
        case lat do
          32.0 -> 12
          -55.0 -> 63
          17.0 -> 37
        end

      for day <- [0, 80, 180], {key, field} <- [{"hydro", :dry_m}, {"wet", :wet_m}] do
        {:ok, a} = Atmosphere.prepare(%{field => 1.0}, site, Epoch.add(t, day * 86400), [])
        {delay, _} = Atmosphere.delay(a, :math.sin(geometric * :math.pi() / 180), 0)
        assert_in_delta delay * 1000, elem(table["#{key}#{day}"], 1), 1.0e-11
      end
    end
  end
end
