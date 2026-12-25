defmodule Orbital.Estimation.FilterReferenceTest do
  use ExUnit.Case, async: true

  alias Orbital.Astro.{
    Scenario,
    EarthOrientation.Series,
    EarthOrientation.Timeline,
    Propagators.Numerical
  }

  alias Orbital.Estimation.{Filter, GNSS, Station}
  alias Orbital.Foundation.Matrix
  alias Orbital.Foundation.{Epoch, Frame, StateVector, Spacecraft, SurfaceSite}

  @root "../orbital_evidence/priv/validation/external_truth"
  defp references(suite) do
    File.stream!("#{@root}/orekit_13_1_7_#{suite}/reference.csv")
    |> Enum.map(fn row ->
      [kind, t, n | rest] = row |> String.trim() |> String.split(",")
      {obs, rv} = rest |> Enum.map(&String.to_float/1) |> Enum.split(String.to_integer(n))
      {x, p} = Enum.split(rv, 6)

      {kind,
       {String.to_float(t), Enum.map(obs, &(&1 / 1000)), Enum.map(x, &(&1 / 1000)),
        Enum.map(p, &(&1 / 1.0e6)) |> Enum.chunk_every(6)}}
    end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  test "filtered PV and station estimates and PV smoothing against Orekit at every node" do
    compare(:extended, references("sequential"))
  end

  test "unscented PV and station estimates against independent Orekit at every node" do
    compare(:unscented, references("unscented"))
  end

  defp compare(method, data) do
    epoch = Epoch.new!(Date.diff(~D[2024-04-12], ~D[2000-01-01]) * 86400, :utc)
    frame = Frame.earth_inertial_j2000()
    site = SurfaceSite.new!("station", -55, 24, altitude_km: 1)

    {:ok, eop} =
      Series.parse(File.read!("#{@root}/orekit_13_1_7_itrf_eop_mission_baseline/finals2000A.all"),
        column_set: :bulletin_b,
        subdaily: []
      )

    {:ok, policy} = Timeline.prepare(eop, Epoch.add(epoch, -5), Epoch.add(epoch, 245))

    for mode <- ["pv", "station"] do
      [{_, _, [x, y, z, vx, vy, vz], prior}] = data[mode <> "-prior"]
      st = StateVector.new!({x, y, z}, {vx, vy, vz}, epoch, frame)
      s = Scenario.new!(:geo, Spacecraft.new!(:sat, 100), st, duration_s: 240, output_step_s: 30)

      obs =
        for {t, observed, _, _} <- data[mode] do
          e = Epoch.add(epoch, t)

          case observed do
            [x, y, z, vx, vy, vz] ->
              GNSS.pv(e, frame, {x, y, z}, {vx, vy, vz}, GNSS.noise(0.003, 0.000015))

            [v] ->
              if rem(round(t), 60) == 0,
                do:
                  Station.new(:range_rate, site, e, [v], [[0.000015 ** 2]],
                    path: :two_way,
                    scaling: :half
                  ),
                else:
                  Station.new(:range, site, e, [v], [[0.003 ** 2]],
                    path: :two_way,
                    scaling: :half
                  )
          end
        end

      opts = [
        covariance: prior,
        smoother: mode == "pv" and method == :extended,
        method: method,
        editing: false,
        frame_policy: policy,
        process_noise: {:snc, [frame: :inertial, psd: {1.0e-12, 1.0e-12, 1.0e-12}]}
      ]

      opts =
        if method == :extended,
          do: Keyword.put(opts, :relinearize, :every_update),
          else: Keyword.put(opts, :sigma_points, alpha: if(mode == "pv", do: 1.0, else: 0.5))

      {:ok, r} = Filter.run(s, [{Numerical.Gravity, []}], obs, opts)
      assert r.counts == %{accepted: 8}
      cases = [{tl(r.nodes), data[mode], :filtered}]

      cases =
        if opts[:smoother],
          do: [{r.nodes, data["smooth"], :smoothed} | cases],
          else: cases

      for {nodes, expected, key} <- cases do
        errors =
          Enum.zip_with(nodes, expected, fn n, {_, _, ref, cov} ->
            delta = Enum.map(Matrix.sub(n[key], ref), &abs/1)
            sigma = Enum.map(Matrix.diag(cov), &:math.sqrt/1)

            ce =
              for {row, i} <- Enum.with_index(Filter.Result.covariance(n, key)),
                  {v, j} <- Enum.with_index(row),
                  do:
                    abs(v - Enum.at(Enum.at(cov, i), j)) / (Enum.at(sigma, i) * Enum.at(sigma, j))

            [
              Enum.max(Enum.take(delta, 3)),
              Enum.max(Enum.drop(delta, 3)),
              Enum.max(ce),
              Enum.max(Enum.zip_with(delta, sigma, &(&1 / &2)))
            ]
          end)
          |> Matrix.transpose()
          |> Enum.map(&Enum.max/1)

        if System.get_env("OD_METRICS"), do: IO.inspect({method, mode, key, errors})
        [pos, vel, cov, scaled] = errors
        assert scaled < 0.1
        assert pos < if(mode == "pv", do: 1.0e-7, else: 4.0e-5)
        assert vel < if(mode == "pv", do: 1.0e-9, else: 1.0e-6)
        assert cov < 1.0e-7
      end
    end
  end
end
