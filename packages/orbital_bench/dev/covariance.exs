# From orbital_events: ERL_FLAGS="+S 1:1" mix run ../orbital_bench/dev/covariance.exs
alias Orbital.Astro.{Scenario, StateCovariance}
alias Orbital.Astro.ForceModels.AtmosphericDrag
alias Orbital.Astro.Propagators.Numerical
alias Orbital.Events.Events.Products
alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, SurfaceSite}

defmodule CovarianceBench do
  def timing(f, repeats) do
    f.()

    times =
      for _ <- 1..repeats do
        :erlang.garbage_collect()
        {us, _} = :timer.tc(f)
        us
      end

    Enum.at(Enum.sort(times), div(repeats, 2))
  end
end

st = StateVector.new!({6900, 0, 0}, {0, 7.6, 0}, Epoch.new!(0), Frame.earth_inertial_j2000())
forces = [{Numerical.Gravity, [degree: 2]}, {AtmosphericDrag, []}]
craft = Spacecraft.new!(:craft, 100, area_m2: 1, drag_coefficient: 2.2)
int = {Numerical.DOP853, [max_step_s: 60, retain_steps: 4096]}
baseline = "--baseline" in System.argv()

for n <- [24, 1440, 8640] do
  s = Scenario.new!(:bench, craft, st, duration_s: 86400, output_step_s: 86400 / (n - 1))

  state = fn ->
    {:ok, r} = Numerical.propagate(s, forces, int)
    r
  end

  stm = fn ->
    {:ok, r} = Numerical.propagate_variational(s, forces, int, [])
    r
  end

  IO.inspect({n, CovarianceBench.timing(state, 7), CovarianceBench.timing(stm, 7)},
    label: "N, state us, STM us"
  )

  unless baseline do
    {:ok, c} = StateCovariance.new(st, {:factor, Orbital.Foundation.Matrix.identity(6)})

    for opts <- [[], [process_noise: {:snc, [frame: :ric, psd: {1.0e-12, 2.0e-12, 1.0e-12}]}]] do
      run = fn ->
        {:ok, r} = Numerical.propagate_covariance(s, forces, int, c, opts)
        r
      end

      r = run.()

      q = fn ->
        for i <- 1..1000 do
          {:ok, _} = Numerical.covariance_at(r, i * 85.17)
        end
      end

      IO.inspect({n, opts, CovarianceBench.timing(run, 7), CovarianceBench.timing(q, 7) / 1000},
        label: "N, noise, covariance us, dense query us"
      )
    end
  end
end

s = Scenario.new!(:windows, craft, st, duration_s: 21600, output_step_s: 30)
{:ok, tr} = Numerical.propagate(s, forces, int)
station = SurfaceSite.new!(:site, 5, 75)

bindings =
  if baseline do
    [{tr, []}]
  else
    {:ok, c} = StateCovariance.new(st, {:factor, Orbital.Foundation.Matrix.identity(6)})
    {:ok, r} = Numerical.propagate_covariance(s, forces, int, c)
    [{tr, []}, {r.trajectory, []}, {r.trajectory, [window_margins: {r, 3}]}]
  end

for {tr, opts} <- bindings do
  for {kind, f} <- [
        access: fn ->
          Products.access(tr, [ground_station: station, earth_orientation: :synthetic] ++ opts)
        end,
        eclipse: fn -> Products.eclipse(tr, opts) end
      ] do
    {:ok, events} = f.()

    IO.inspect({kind, opts != [], length(events), CovarianceBench.timing(f, 31)},
      label: "product, margins, windows, median us"
    )
  end
end
