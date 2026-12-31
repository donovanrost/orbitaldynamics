# Run from orbital_astro with SURFACE_TRACE=/tmp/stages MIX_ENV=test mix run dev/surface_forces.exs
alias Orbital.Astro.{Scenario, ForceModels.AtmosphericDrag, ForceModels.ThirdBody}
alias Orbital.Astro.Environment.{AnalyticSun, AnalyticMoon, Ephemeris, Shadow}
alias Orbital.Astro.ForceModels.SolarRadiationPressure, as: SRP
alias Orbital.Astro.Propagators.Numerical
alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector}

defmodule StageCapture do
  defdelegate prepare(opts, context), to: SRP
  defdelegate describe(p), to: SRP
  defdelegate position_handles(p), to: SRP
  defdelegate bind_positions(p, slots), to: SRP
  defdelegate switching_margins(p, t, r), to: SRP

  def acceleration(p, t, r, v, stage) do
    Process.put(:stages, [{t, r, v, elem(stage, p.sun_slot)} | Process.get(:stages, [])])
    SRP.acceleration(p, t, r, v, stage)
  end

  def row({t, r, v, sun}, drag, pressure) do
    {:ok, {h, rho, air, u, a, _}} = AtmosphericDrag.terms(drag, t, r, v)
    ^a = AtmosphericDrag.acceleration(drag, t, r, v, nil)
    {^a, dr, dv, [dc]} = AtmosphericDrag.partials(drag, t, r, v, nil, [:drag_coefficient])
    {nu, g} = Shadow.lighting(r, sun, [{{0.0, 0.0, 0.0}, pressure.earth_radius_km}], true)
    {:ok, [m]} = SRP.switching_margins(pressure, t, r)
    b = SRP.acceleration(pressure, t, r, v, nil)

    {bp, pr, nil, [cr]} =
      SRP.partials(pressure, t, r, v, nil, [:solar_radiation_pressure_coefficient])

    [t, r, v, sun, h, rho, air, u, a, dr, dv, dc, nu, g, m, b, bp, pr, cr]
  end

  def line(row) do
    Enum.flat_map(row, fn
      x when is_tuple(x) -> Tuple.to_list(x)
      x -> [x]
    end)
    |> Enum.map_join(",", &Float.to_string(&1 * 1.0))
  end
end

craft =
  Spacecraft.new!(:probe, 250.0,
    area_m2: 2.0,
    drag_coefficient: 2.2,
    solar_radiation_pressure_area_m2: 2.0,
    solar_radiation_pressure_coefficient: 1.3
  )

out = System.fetch_env!("SURFACE_TRACE")

File.write!(
  out <> ".csv",
  "# TDB s,r,v,Sun,h,rho,air,u,drag,dr,dv,dCd,visible,gradient,margins,pressure,variational pressure,dr,dCr\n"
)

for origin <- [0, 820_497_600] do
  epoch = Epoch.new!(origin, :tdb)

  state =
    StateVector.new!({7000.0, 0.0, 0.0}, {0.0, 7.55, 0.0}, epoch, Frame.earth_inertial_j2000())

  scenario = Scenario.new!(:probe, craft, state, duration_s: 6000, output_step_s: 60)
  span = {epoch, Epoch.add(epoch, 6000)}
  gm = Orbital.Astro.Trajectory.Numerical.third_body_gm()

  bodies =
    for {key, mod} <- [sun: AnalyticSun, moon: AnalyticMoon] do
      {:ok, h} =
        if origin == 0 do
          mod.prepare(span, outputs: :position)
        else
          {:ok, k} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")
          Ephemeris.prepare(k, key, :earth, span, axes: :eci_j2000, outputs: :position)
        end

      {h, gm[key], "gm_de440.tpc"}
    end

  opts = [sun: elem(hd(bodies), 0)]

  forces = [
    {Numerical.Gravity, [degree: 0]},
    {AtmosphericDrag, []},
    {ThirdBody, bodies},
    {StageCapture, opts}
  ]

  Process.put(:stages, [])

  {:ok, tr} =
    Numerical.propagate(
      scenario,
      forces,
      {Numerical.DOP853, [max_step_s: 60, retain_steps: 4096]}
    )

  {:ok, d} = AtmosphericDrag.prepare([], scenario)
  {:ok, drag, _} = AtmosphericDrag.prepare_partials(d, :analytic)
  {:ok, p} = SRP.prepare(opts, scenario)
  stages = Enum.reverse(Process.get(:stages))
  rows = Enum.map(stages, &StageCapture.row(&1, drag, p))

  # Record the independent scalar terms, including the actual ordered sum.
  alias Orbital.Astro.ForceModels.Force
  models = List.replace_at(forces, 3, {SRP, opts})
  {:ok, prepared} = Force.prepare_all(models, scenario, :acceleration)
  rhs = Force.compile(prepared)

  arc =
    for {t, r, v, sun} <- stages do
      parts = for {m, q} <- prepared, do: m.acceleration(q, t, r, v, nil)
      [StageCapture.line([t, r, v, sun] ++ parts ++ [rhs.(t, r, v)]), "\n"]
    end

  File.write!(out <> ".arc.#{origin}", arc)
  indices = Enum.with_index(rows)
  {_, penumbra} = Enum.min_by(indices, fn {row, _} -> abs(Enum.at(row, 12) - 0.5) end)
  {_, shadow} = Enum.find(indices, fn {row, _} -> Enum.at(row, 12) == 0.0 end)
  selected = for i <- [0, penumbra, shadow, length(arc) - 1], do: Enum.at(arc, i)
  File.write!(out <> ".arc.csv", selected, if(origin == 0, do: [], else: [:append]))

  IO.inspect({origin, length(rows), tr.assumptions.controller.stats, List.last(tr.states)})
  ends = for {_, t, _} <- Tuple.to_list(tr.assumptions.dense_ephemeris.segments), do: t + origin

  contacts =
    for row <- rows,
        hd(row) in ends,
        Enum.any?(Tuple.to_list(Enum.at(row, 14)), &(abs(&1) < 1.0e-8)),
        do: hd(row)

  contacts = Enum.uniq(contacts)
  4 = length(contacts)
  stats = tr.assumptions.controller.stats
  last = List.last(tr.states)

  summary = [
    "# origin #{origin} stats #{inspect(stats)}\n",
    "# final #{StageCapture.line([last.position_km, last.velocity_km_s])}\n",
    "# contacts #{StageCapture.line(contacts)}\n"
  ]

  # Include the accepted endpoint (last evaluation at that time) and stages
  # strictly before and after the contact. Preserve actual evaluation order.
  chosen =
    Enum.flat_map(contacts, fn t ->
      prior = Enum.max(for [at | _] <- rows, at < t, do: at)
      later = Enum.min(for [at | _] <- rows, at > t, do: at)
      [prior, t, later]
    end)

  chosen =
    chosen ++
      [
        hd(Enum.min_by(rows, &abs(Enum.at(&1, 12) - 0.5))),
        hd(Enum.min_by(rows, &elem(Enum.at(&1, 14), 1)))
      ]

  witnesses =
    rows
    |> Enum.with_index()
    |> Enum.filter(fn {[at | _], _} -> at in chosen or at == origin or at == origin + 6000 end)
    |> Map.new(fn {row, i} -> {hd(row), {i, row}} end)
    |> Map.values()
    |> Enum.sort()

  File.write!(
    out <> ".csv",
    [summary, Enum.map(witnesses, fn {_, row} -> [StageCapture.line(row), "\n"] end)],
    [:append]
  )

  File.write!(out <> ".#{origin}", Enum.map(rows, &[StageCapture.line(&1), "\n"]))

  if origin == 0 do
    alias Orbital.Foundation.Vector3, as: V
    sun = Ephemeris.position(p.sun, 0.0)
    axis = V.scale(sun, -7000.0 / V.norm(sun))
    side = V.cross(axis, {0.0, 0.0, 1.0})
    point = fn y -> V.add(axis, V.scale(side, y / V.norm(side))) end

    contacts =
      for branch <- [0, 1], reduce: [] do
        acc ->
          {lo, hi} =
            Enum.reduce(1..60, {6300.0, 6450.0}, fn _, {l, h} ->
              mid = (l + h) / 2
              {:ok, [m]} = SRP.switching_margins(p, 0.0, point.(mid))
              if elem(m, branch) > 0, do: {l, mid}, else: {mid, h}
            end)

          [lo, hi | acc]
      end

    grid =
      for y <- contacts ++ Enum.map(-1000..1000, &(6378.1363 + &1 / 20)) do
        StageCapture.row(
          {0.0, point.(y), state.velocity_km_s, Ephemeris.position(p.sun, 0.0)},
          drag,
          p
        )
      end

    File.write!(out <> ".grid", Enum.map(grid, &[StageCapture.line(&1), "\n"]))
  end
end
