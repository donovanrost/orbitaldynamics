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

for n <- [24, 1440, 8640], "--windows" not in System.argv() do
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

alias Orbital.Events.EventSearch.Source
alias Orbital.Foundation.Pointing

target =
  Source.new!(
    fn t ->
      {:ok, %{st | epoch: Epoch.new!(t), position_km: {0, 0, 0}, velocity_km_s: {0, 0, 0}}}
    end,
    st.epoch,
    List.last(tr.states).epoch,
    st.frame,
    %{}
  )

pose = Pointing.new!(st.frame, {1, 0, 0, 0})

fov = [
  target: target,
  pose_at: fn _ -> {:ok, pose} end,
  boresight_body: {1, 0, 0.1},
  half_angle_deg: 6
]

bindings =
  if baseline do
    [{:off, tr, []}]
  else
    {:ok, c} = StateCovariance.new(st, {:factor, Orbital.Foundation.Matrix.identity(6)})
    {:ok, r} = Numerical.propagate_covariance(s, forces, int, c)
    m = [covariance: r, k: 3]

    [
      {:off, tr, []},
      {:dense, r.trajectory, []},
      {:margins, r.trajectory, [window_margins: m]},
      {:band, r.trajectory, [window_margins: m ++ [near_miss: {:sigma, 3}, validity: false]]},
      {:checked, r.trajectory, [window_margins: m ++ [near_miss: {:sigma, 3}]]}
    ]
  end

for {mode, tr, opts} <- bindings do
  access = fn site ->
    Products.access(tr, [ground_station: site, earth_orientation: :synthetic] ++ opts)
  end

  for {kind, f} <- [
        access: fn -> access.(station) end,
        eclipse: fn -> Products.eclipse(tr, opts) end,
        fov: fn -> Products.field_of_view(tr, fov ++ opts) end,
        stations: fn ->
          for lat <- [5, 14, 23, 32], do: access.(SurfaceSite.new!(:site, lat, 75))
        end
      ] do
    results = List.wrap(f.())

    counts =
      Enum.map(results, fn
        {:ok, %{windows: w, near_misses: m}} -> {length(w), length(m)}
        {:ok, w} -> {length(w), 0}
      end)

    if mode == :off and kind in [:access, :eclipse],
      do:
        IO.inspect(
          {kind,
           :erlang.md5(:erlang.term_to_binary(elem(hd(results), 1), [:deterministic]))
           |> Base.encode16()}
        )

    IO.inspect(
      {kind, mode, counts, CovarianceBench.timing(f, if(kind == :stations, do: 9, else: 31))},
      label: "product, mode, window/miss counts, median us"
    )
  end
end
