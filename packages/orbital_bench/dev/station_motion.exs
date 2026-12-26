# From orbital_estimation: mix run ../orbital_bench/dev/station_motion.exs
alias Orbital.Astro.{
  EarthOrientation.Series,
  EarthOrientation.Timeline,
  Environment.Ephemeris,
  StationMotion,
  Topocentric
}

alias Orbital.Astro.StationMotion.{BLQ, Site}
alias Orbital.Foundation.{CentralBody, Epoch, SurfaceSite}

defmodule MotionBench do
  def median(fun, n \\ 5) do
    fun.()
    for(_ <- 1..n, do: elem(:timer.tc(fun), 0)) |> Enum.sort() |> Enum.at(div(n, 2))
  end

  def setup do
    dir = "../orbital_astro/test/fixtures"
    t = Epoch.new!((61345 - 51544.5) * 86400 + 3600, :utc)
    window = {Epoch.add(t, -10), Epoch.add(t, 10010)}
    {:ok, series} = Series.parse(File.read!(dir <> "/earth_orientation/b_end.txt"))
    {:ok, tl} = Timeline.prepare(series, elem(window, 0), elem(window, 1))
    {:ok, k} = Ephemeris.load(dir <> "/ephemeris/de440s-excerpt.bsp")
    {:ok, sun} = Ephemeris.prepare(k, :sun, :earth, window)
    {:ok, moon} = Ephemeris.prepare(k, :moon, :earth, window)
    {:ok, blq} = BLQ.parse(File.read!(dir <> "/station_motion/hardisp.blq"))

    sites =
      for i <- 1..50 do
        surface = SurfaceSite.new!("S#{i}", 35 + i / 100, -120 + i / 100)
        topo = Topocentric.prepare(surface, CentralBody.earth())

        Site.new!(surface.id, topo.origin,
          velocity_m_year: {0.012, -0.021, 0.003},
          reference_epoch: Epoch.new!(0, :tt),
          blq: blq[if(rem(i, 2) == 0, do: "ONSALA", else: "REYKJAVIK")]
        )
      end

    backend =
      if path = System.get_env("OCEAN_NIF") do
        :ok = Orbital.Astro.StationMotion.Native.load(path)
        :native
      else
        :elixir
      end

    {t, sites, %{backend: backend, models: [:plate, :pole, :solid, :ocean], sun: sun, moon: moon},
     %{frame_policy: tl}}
  end

  def sweep do
    {t, sites, config, env} = setup()

    for {n, count} <- [{10, 100}, {1, 1}, {1, 100}, {50, 100}, {1, 10000}] do
      pairs = for i <- 0..(count - 1), s <- Enum.take(sites, n), do: {s, Epoch.add(t, i)}

      for models <- [[], [:plate], [:pole], [:solid], [:ocean], config.models] do
        model = %{config | models: models}
        run = fn -> StationMotion.evaluate(model, pairs, env) end
        Enum.each(run.(), fn {:ok, _} -> :ok end)

        IO.inspect({n, count, models, median(run, if(count > 100, do: 3, else: 7)) / (n * count)},
          label: "sites, epochs, models, us/pair"
        )
      end
    end
  end
end

defmodule TrackingBench do
  alias Orbital.Astro.{FrameTransform, Scenario, Propagators.Numerical}
  alias Orbital.Estimation.{Station, Problem}
  alias Orbital.Foundation.{Frame, Matrix, Spacecraft, StateVector, Vector3}

  def run do
    {t, sites, config, env} = MotionBench.setup()
    frame = Frame.earth_inertial_j2000()
    policy = env.frame_policy
    {:ok, tr} = FrameTransform.prepare(Frame.itrf(), frame, t, policy)
    topo = Topocentric.prepare(hd(sites).surface, CentralBody.earth())
    {east, north, up} = topo.basis
    p = Vector3.add(topo.origin, Vector3.add(Vector3.scale(up, 700), Vector3.scale(north, 600)))

    state =
      StateVector.new!(
        FrameTransform.position(tr, p),
        FrameTransform.position(tr, Vector3.scale(east, 7.5)),
        t,
        frame
      )

    s =
      Scenario.new!(:bench, Spacecraft.new!(:sat, 100), state, duration_s: 300, output_step_s: 10)

    forces = [{Numerical.Gravity, [degree: 2]}]
    {:ok, arc} = Numerical.propagate(s, forces, {Numerical.DOP853, []})
    states = Map.new(arc.states, &{&1.epoch, &1})

    trial = %{
      s
      | initial_state: %{state | position_km: Vector3.add(state.position_km, {0.4, -0.1, 0.2})}
    }

    for motion <- [nil, config] do
      ctx = %{
        state: state,
        time_options: [],
        central_body: s.central_body,
        frame_policy: policy,
        station_motion: motion
      }

      inputs =
        for st <- arc.states,
            site <- Enum.take(sites, 12),
            {kind, n, sigma} <- [
              {:range, 1, 0.005},
              {:range_rate, 1, 0.00005},
              {:azel, 2, 1.0e-5}
            ] do
          cov = for row <- Matrix.identity(n), do: Enum.map(row, &(&1 * sigma * sigma))

          Station.new(
            kind,
            if(motion, do: site, else: site.surface),
            st.epoch,
            List.duplicate(0, n),
            cov,
            path: :two_way,
            scaling: :half
          )
        end

      prepare = fn -> Station.prepare_many(inputs, ctx) end
      scalar = fn -> Enum.map(inputs, &Station.prepare(&1, ctx)) end

      obs =
        Enum.zip_with(inputs, prepare.(), fn o, {:ok, m} ->
          {:ok, r} = Station.evaluate(m, states, %{})
          %{o | observed: r.predicted}
        end)

      opts = [frame_policy: policy, editing: false, station_motion: motion]
      problem = fn -> {:ok, _} = Problem.prepare(trial, forces, obs, opts) end

      fit = fn ->
        {:ok, %{termination: :converged}} = Orbital.Estimation.estimate(trial, forces, obs, opts)
      end

      IO.inspect(
        {length(obs), motion != nil, if(!motion, do: MotionBench.median(scalar)),
         MotionBench.median(prepare), MotionBench.median(problem), MotionBench.median(fit)},
        label: "observations, motion, scalar/batch/problem/fit us"
      )
    end
  end
end

if System.argv() == ["fit"], do: TrackingBench.run(), else: MotionBench.sweep()
