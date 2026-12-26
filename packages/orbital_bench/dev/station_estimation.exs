# From orbital_estimation: mix run ../orbital_bench/dev/station_estimation.exs
alias Orbital.Astro.{EarthOrientation.Timeline, FrameTransform, Propagators.Numerical, Scenario}
alias Orbital.Estimation.{GNSS, Station}
alias Orbital.Foundation.Matrix

alias Orbital.Foundation.{
  CentralBody,
  Epoch,
  Frame,
  Spacecraft,
  StateVector,
  SurfaceSite,
  Vector3
}

defmodule StationBench do
  def median(fun, n) do
    fun.()

    for(_ <- 1..9, do: elem(:timer.tc(fn -> Enum.each(1..n, fn _ -> fun.() end) end), 0) / n)
    |> Enum.sort()
    |> Enum.at(4)
  end

  def run do
    {t, source} =
      if "measured" in System.argv() do
        {:ok, series} =
          Orbital.Astro.EarthOrientation.Series.parse(
            File.read!("../orbital_astro/test/fixtures/earth_orientation/b_end.txt")
          )

        {Epoch.new!((61345 - 51544.5) * 86400 + 3600, :utc), series}
      else
        {Epoch.new!(830_000_000.0, :utc), :nominal}
      end

    site = SurfaceSite.new!(:station, 35, -120)
    frame = Frame.earth_inertial_j2000()
    {:ok, policy} = Timeline.prepare(source, Epoch.add(t, -10), Epoch.add(t, 601))
    {:ok, tr} = FrameTransform.prepare(Frame.itrf(), frame, t, policy)
    topo = Orbital.Astro.Topocentric.prepare(site, CentralBody.earth())
    {east, north, up} = topo.basis
    p = Vector3.add(topo.origin, Vector3.add(Vector3.scale(up, 700), Vector3.scale(north, 600)))

    state =
      StateVector.new!(
        FrameTransform.position(tr, p),
        FrameTransform.position(tr, Vector3.scale(east, 7.5)),
        t,
        frame
      )

    ctx = %{
      state: state,
      time_options: [],
      central_body: CentralBody.earth(),
      frame_policy: policy
    }

    for path <- [:downlink, :two_way],
        k <- [:range, :range_rate, :integrated_rate, :azel, :radec],
        atm <- [nil, %{dry_m: 2.3, wet_m: 0.12}] do
      n = if k in [:azel, :radec], do: 2, else: 1

      o =
        Station.new(k, site, t, List.duplicate(0, n), Matrix.identity(n),
          path: path,
          scaling: if(path == :two_way, do: :half),
          interval: 2,
          atmosphere: atm,
          refraction: atm != nil
        )

      prepare = fn -> Station.prepare(o, ctx) end
      {:ok, m} = prepare.()
      states = Map.new(m.epochs, &{&1, state})
      eval = fn -> {:ok, _} = Station.evaluate(m, states, %{}) end

      IO.inspect({path, k, atm != nil, median(prepare, 500), median(eval, 500)},
        label: "atmosphere, prepare and evaluate us"
      )
    end

    tx = SurfaceSite.new!(:transmitter, 36, -119)
    start = Epoch.add(t, -5)
    {:ok, profile} = Station.Frequency.new([{start, 7.2e9}], [{start, 1000}])

    for tag <- [:receive, :transmit],
        kind <- [:range, :frequency, :integrated_frequency],
        ion <- [nil, %{uplink: {:stec, 40}, downlink: {:vtec, 30, {:single_layer, 450, 6371}}}] do
      o =
        Station.new(kind, site, t, 0, [[1]],
          path: :three_way,
          transmitter: tx,
          tag: tag,
          scaling: if(kind == :range, do: :round_trip),
          interval: 2,
          uplink_hz: profile,
          turnaround: {880, 749},
          ionosphere: ion
        )

      prepare = fn -> Station.prepare(o, ctx) end
      {:ok, m} = prepare.()
      states = Map.new(m.epochs, &{&1, state})
      eval = fn -> {:ok, _} = Station.evaluate(m, states, %{}) end

      IO.inspect({tag, kind, ion != nil, median(prepare, 500), median(eval, 500)},
        label: "three-way tag, kind, ionosphere, prepare and evaluate us"
      )
    end

    s =
      Scenario.new!(:bench, Spacecraft.new!(:sat, 100), state, duration_s: 300, output_step_s: 10)

    forces = [{Numerical.Gravity, [degree: 2]}]
    {:ok, arc} = Numerical.propagate(s, forces, {Numerical.DOP853, []})

    trial = %{
      s
      | initial_state: %{state | position_km: Vector3.add(state.position_km, {0.4, -0.1, 0.2})}
    }

    for mode <- [:station, :gnss] do
      obs =
        Enum.flat_map(arc.states, fn st ->
          if mode == :gnss do
            [
              GNSS.pv(
                st.epoch,
                frame,
                st.position_km,
                st.velocity_km_s,
                GNSS.noise(0.005, 0.00005)
              )
            ]
          else
            for {kind, sigmas} <- [range: [0.005], range_rate: [0.00005], azel: [1.0e-5, 1.0e-5]] do
              cov =
                Enum.with_index(sigmas, fn sigma, i ->
                  List.replace_at(List.duplicate(0, length(sigmas)), i, sigma * sigma)
                end)

              o =
                Station.new(kind, site, st.epoch, List.duplicate(0, length(sigmas)), cov,
                  path: :two_way,
                  scaling: :half
                )

              {:ok, m} = Station.prepare(o, ctx)
              {:ok, result} = Station.evaluate(m, %{st.epoch => st}, %{})
              %{o | observed: result.predicted}
            end
          end
        end)

      run = fn ->
        {:ok, r} =
          Orbital.Estimation.estimate(trial, forces, obs,
            profile: true,
            editing: false,
            frame_policy: policy
          )

        :converged = r.termination
        r
      end

      run.()

      stages =
        for _ <- 1..9 do
          {total, r} = :timer.tc(run)

          [
            total
            | Enum.map([:propagation_us, :evaluation_us, :qr_us, :solution_us], fn key ->
                Enum.sum(Enum.map(r.history, &Map.fetch!(&1, key))) / length(r.history)
              end)
          ]
        end

      IO.inspect(
        {mode,
         stages |> Enum.zip() |> Enum.map(&(Tuple.to_list(&1) |> Enum.sort() |> Enum.at(4)))},
        label: "fit wall and per-linearization stages us"
      )
    end
  end
end

StationBench.run()
