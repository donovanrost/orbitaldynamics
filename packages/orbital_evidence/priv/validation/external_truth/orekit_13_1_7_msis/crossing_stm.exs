alias Orbital.Astro.{
  EarthOrientation.Timeline,
  Environment.NRLMSISE00,
  ForceModels.AtmosphericDrag,
  Propagators.Numerical,
  ReferenceData,
  Scenario
}

alias Orbital.Astro.ReferenceData.MsisWeather
alias Orbital.Foundation.{Epoch, Frame, StateVector, Spacecraft}
[file | options] = System.argv()
{:ok, input} = ReferenceData.ingest(:celestrak_sw_csv, File.read!(file), source: "CelesTrak")
{:ok, weather} = MsisWeather.prepare(input)

date = "2024-05-10"
height = 250
day = Date.from_iso8601!(date)
epoch = Epoch.new!(Date.diff(day, ~D[2000-01-01]) * 86400 - 43200, :utc)
radius = 6378.1363 + height
speed = :math.sqrt(398_600.4418 * (2 / radius - 1 / (radius + 100)))

state =
  StateVector.new!(
    {radius, 0, 0},
    {0, speed * 0.6, speed * 0.8},
    epoch,
    Frame.earth_inertial_j2000()
  )

craft = Spacecraft.new!(:leo, 250, area_m2: 1, drag_coefficient: 2.2)
s = Scenario.new!(:leo, craft, state, duration_s: 86_400, output_step_s: 86400)
{:ok, timeline} = Timeline.prepare(:nominal, epoch, Epoch.shift(epoch, 86_400))
atm = [weather: weather, body_frame: {:iers, timeline}]
gravity = [{Numerical.Gravity, [degree: 2, order: 0]}]
forces = gravity ++ [{AtmosphericDrag, [atmosphere_provider: {NRLMSISE00, atm}]}]

integrator =
  {Numerical.DOP853,
   [max_step_s: 20, rel: 2.0e-14, abs_position_km: 1.0e-10, abs_velocity_km_s: 1.0e-11]}

flow = fn initial, solver ->
  {:ok, result} =
    Numerical.propagate(%{s | initial_state: initial, output_step_s: 120}, forces, solver)

  crossings =
    result.states
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.count(fn [a, b] ->
      (Orbital.Foundation.Vector3.norm(a.position_km) - 6678.137) *
        (Orbital.Foundation.Vector3.norm(b.position_km) - 6678.137) < 0
    end)

  case Process.get(:crossings) do
    nil ->
      IO.inspect(crossings, label: "nominal geocentric-shell crossings")
      Process.put(:crossings, crossings)

    ^crossings ->
      :ok

    count ->
      raise "expected #{count} shell crossings, found #{crossings}"
  end

  last = List.last(result.states)
  Tuple.to_list(last.position_km) ++ Tuple.to_list(last.velocity_km_s)
end

tight = {Numerical.DOP853, Keyword.put(elem(integrator, 1), :max_step_s, 5)}
norm = fn v -> :math.sqrt(Enum.sum(Enum.map(v, &(&1 * &1)))) end
difference = fn l, r -> Enum.zip_with(l, r, &-/2) end
pos = fn v -> Enum.take(v, 3) end

IO.inspect(1000 * norm.(difference.(pos.(flow.(state, integrator)), pos.(flow.(state, tight)))),
  label: "one-day endpoint m (20 vs 5 s)"
)

[phi, vacuum] =
  for force <- [forces, gravity] do
    {:ok, out} = Numerical.propagate_variational(s, force, integrator, [])
    List.last(out.stm) |> Enum.take(18)
  end

scale = norm.(difference.(phi, vacuum))

central = fn i, h ->
  key = if i < 3, do: :position_km, else: :velocity_km_s
  j = rem(i, 3)
  nominal = Map.fetch!(state, key)

  [plus, minus] =
    for sign <- [1, -1] do
      initial = Map.put(state, key, put_elem(nominal, j, elem(nominal, j) + sign * h))
      pos.(flow.(initial, if("tight" in options, do: tight, else: integrator)))
    end

  Enum.map(difference.(plus, minus), &(&1 / (2 * h)))
end

columns =
  for i <- 0..5 do
    h = if i < 3, do: 0.2, else: 0.0002
    [a, b, c] = for step <- [h, h / 2, h / 4], do: central.(i, step)

    extrapolate = fn large, small ->
      Enum.zip_with(large, small, fn x, y -> (4 * y - x) / 3 end)
    end

    {extrapolate.(a, b), extrapolate.(b, c)}
  end

matrix = fn k -> for row <- 0..2, col <- columns, do: Enum.at(elem(col, k), row) end

for k <- [0, 1],
    do:
      IO.inspect(norm.(difference.(phi, matrix.(k))) / scale,
        label: "flow/variational residual (fraction of drag-induced position rows)"
      )

IO.inspect(norm.(difference.(matrix.(0), matrix.(1))) / scale,
  label: "Richardson refinement discrepancy"
)
