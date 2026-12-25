# Run with mix run dev/earth_orientation_bench.exs from orbital_astro.
alias Orbital.Astro.{EarthOrientation, FrameTransform}
alias Orbital.Astro.EarthOrientation.{CIPTable, Model, Parameters}
alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector, Vector3}

start = Date.diff(~D[2024-01-01], ~D[2000-01-01]) * 86400 - 43200
days = 366
stop = start + days * 86400
:rand.seed(:exsss, {2006, 2000, 2010})

times = [
  start,
  start + 0.001,
  stop - 0.001,
  stop | for(i <- 0..(days * 4 - 1), do: start + (i + :rand.uniform()) * 21600)
]

truth = Enum.map(times, &Model.xys/1)

for h <- [3600, 14400] do
  {build_us, {:ok, table}} = :timer.tc(fn -> CIPTable.build(start, stop, h) end)

  errors =
    Enum.zip_with(times, truth, fn t, {x, y, s} ->
      {:ok, {a, b, c}} = CIPTable.lookup(table, t)
      {abs(x - a), abs(y - b), abs(s - c)}
    end)

  maxima = for i <- 0..2, do: Enum.max_by(errors, &elem(&1, i)) |> elem(i)

  IO.inspect(%{
    step_s: h,
    build_us_per_day: build_us / days,
    bytes: :erts_debug.size(table) * :erlang.system_info(:wordsize),
    max_error_rad: maxima
  })
end

rates =
  for t <- times do
    {ax, ay, _} = Model.xys(t - 30)
    {bx, by, _} = Model.xys(t + 30)
    Vector3.norm({bx - ax, by - ay, 0}) / 60
  end

IO.inspect(%{
  peak_cip_rate_rad_s: Enum.max(rates),
  speed_at_7000_km_m_s: Enum.max(rates) * 7.0e6,
  fixed_pole_tio_rate_rad_s: abs(Model.sp(Model.centuries(60)) / 60)
})

{:ok, p} =
  Parameters.new(%{
    ut1_utc_s: 0.1,
    xp_arcsec: 0.2,
    yp_arcsec: 0.3,
    dx_mas: 0.1,
    dy_mas: 0.2,
    lod_s: 0.001
  })

{build_us, {:ok, table}} = :timer.tc(fn -> CIPTable.build(start, stop) end)
sat = StateVector.new!({7000, 100, 200}, {0, 7.5, 1}, Epoch.new!(start, :tt), Frame.gcrf())
target = Frame.itrf()
body = CentralBody.earth()
# Keep query epochs in the interior so that TT and UTC offsets cannot cross the span boundary.
states = for t <- times, do: %{sat | epoch: Epoch.new!(t, :tt)}

measure = fn fun ->
  runs =
    for _ <- 1..5 do
      {us, :ok} = :timer.tc(fn -> Enum.each(states, fun) end)
      us / length(states)
    end

  Enum.at(Enum.sort(runs), 2)
end

IO.inspect(%{
  exact_xys_us: measure.(fn s -> Model.xys(Epoch.to_seconds(s.epoch)) end),
  lookup_us: measure.(fn s -> {:ok, _} = CIPTable.lookup(table, Epoch.to_seconds(s.epoch)) end)
})

[exact, interpolated] =
  for source <- [:exact, table] do
    lean =
      measure.(fn s ->
        {:ok, r} = EarthOrientation.rotation(s.epoch, p, source)
        EarthOrientation.state(r, s.position_km, s.velocity_km_s, :forward)
      end)

    facade =
      measure.(fn s ->
        {:ok, _} = FrameTransform.transform(s, target, body, {:iers, p, source})
      end)

    IO.inspect(%{interpolated: source != :exact, lean_us: lean, facade_us: facade})
    lean
  end

IO.inspect(%{break_even_states_for_span: ceil(build_us / (exact - interpolated))})

alias Orbital.Astro.{AccessGeometry, LocalOrbitalFrame, Topocentric}
alias Orbital.Astro.EarthOrientation.Timeline
alias Orbital.Foundation.SurfaceSite

site = SurfaceSite.new!(:station, 38, -71)
topo = Topocentric.prepare(site, body)
constants = AccessGeometry.site(site, body)

timeline = %Timeline{source: p, cip: table, predicted: :allow}

{:ok, local} = LocalOrbitalFrame.prepare(sat, :vnc, :rotating, {-0.008, 0, 0})

{:ok, both} = Parameters.new(Map.merge(p.supplied, %{dpsi_mas: -52.195, deps_mas: -3.875}))
legacy = {:fk5, both, :published_iau1980}

for {name, src, dst, policy} <- [
      {:fk5_nominal, Frame.gcrf(), Frame.tod_fk5(), :model_only},
      {:fk5_iers, Frame.gcrf(), Frame.tod_fk5(), both},
      {:fk5_published, Frame.gcrf(), Frame.tod_fk5(), legacy},
      {:fk5_terrestrial, Frame.gcrf(), Frame.itrf(), legacy},
      {:fk5_direct, Frame.itrf(), Frame.tod_fk5(), legacy},
      {:fk5_via_cio, Frame.itrf(), Frame.tod_fk5(), both},
      {:mod, Frame.gcrf(), Frame.mod(), :model_only},
      {:tod_exact, Frame.gcrf(), Frame.tod(), :model_only},
      {:tod_table, Frame.gcrf(), Frame.tod(), {:iers, p, table}},
      {:teme_fixed, Frame.teme(), Frame.itrf(), p}
    ] do
  {:ok, r} = FrameTransform.prepare(src, dst, sat.epoch, policy)

  IO.inspect(%{
    path: name,
    prepare_us:
      measure.(fn s -> {:ok, _} = FrameTransform.prepare(src, dst, s.epoch, policy) end),
    apply_us: measure.(fn s -> FrameTransform.apply(r, s.position_km, s.velocity_km_s) end)
  })
end

IO.inspect(%{
  timeline_position_us:
    measure.(fn s ->
      {:ok, r} = Timeline.rotation_at(timeline, s.epoch, s.frame)
      EarthOrientation.position(r, s.position_km, :forward)
    end),
  elevation_us: measure.(fn s -> AccessGeometry.fixed_elevation(s.position_km, constants) end),
  local_prepare_us:
    measure.(fn s -> LocalOrbitalFrame.prepare(s, :vnc, :rotating, {-0.008, 0, 0}) end),
  local_apply_us:
    measure.(fn s -> LocalOrbitalFrame.to_local(local, s.position_km, s.velocity_km_s) end),
  look_angles_us:
    measure.(fn s -> Topocentric.look_angles(topo, s.position_km, s.velocity_km_s) end)
})

max_tod_error =
  Enum.reduce(times, 0.0, fn tt, max_error ->
    exact = Model.pnm06a(Model.centuries(tt))
    {:ok, m} = CIPTable.tod(table, tt)

    Enum.reduce(0..2, max_error, fn i, acc ->
      Enum.reduce(0..2, acc, fn j, bound ->
        max(bound, abs(elem(elem(m, i), j) - elem(elem(exact, i), j)))
      end)
    end)
  end)

IO.inspect(%{max_tod_component_error: max_tod_error})
