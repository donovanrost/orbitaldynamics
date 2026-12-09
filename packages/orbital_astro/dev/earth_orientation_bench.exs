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
  exact_xys_us: measure.(fn s -> Model.xys(s.epoch.seconds_since_j2000) end),
  lookup_us: measure.(fn s -> {:ok, _} = CIPTable.lookup(table, s.epoch.seconds_since_j2000) end)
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
