alias Orbital.Astro.{
  EarthOrientation.Timeline,
  Environment.NRLMSISE00,
  ForceModels.AtmosphericDrag,
  Propagators.Numerical,
  ReferenceData,
  Scenario
}

alias Orbital.Astro.ReferenceData.MsisWeather
alias Orbital.Foundation.{Epoch, Frame, StateVector, Spacecraft, Vector3}
[file] = System.argv()
{:ok, input} = ReferenceData.ingest(:celestrak_sw_csv, File.read!(file), source: "CelesTrak")
{:ok, weather} = MsisWeather.prepare(input)

for {date, height} <- [{"2019-12-01", 250}, {"2024-05-10", 400}] do
  day = Date.from_iso8601!(date)
  epoch = Epoch.new!(Date.diff(day, ~D[2000-01-01]) * 86400 - 43200, :utc)
  radius = 6378.1363 + height
  speed = :math.sqrt(398_600.4418 / radius)

  state =
    StateVector.new!(
      {radius, 0, 0},
      {0, speed * 0.6, speed * 0.8},
      epoch,
      Frame.earth_inertial_j2000()
    )

  craft = Spacecraft.new!(:leo, 250, area_m2: 1, drag_coefficient: 2.2)
  s = Scenario.new!(:leo, craft, state, duration_s: 259_200, output_step_s: 86400)
  {:ok, timeline} = Timeline.prepare(:nominal, epoch, Epoch.shift(epoch, 259_200))
  atm = [weather: weather, body_frame: {:iers, timeline}]
  gravity = [{Numerical.Gravity, [degree: 2, order: 0]}]
  forces = gravity ++ [{AtmosphericDrag, [atmosphere_provider: {NRLMSISE00, atm}]}]

  integrator =
    {Numerical.DOP853,
     [max_step_s: 20, rel: 2.0e-14, abs_position_km: 1.0e-10, abs_velocity_km_s: 1.0e-11]}

  [^date | fields] =
    File.read!(Path.join(__DIR__, date <> "-partials.csv")) |> String.trim() |> String.split(",")

  {air, rows} =
    fields
    |> Enum.map(fn field ->
      {x, ""} = Float.parse(field)
      x
    end)
    |> Enum.split(3)

  {:ok, p} = AtmosphericDrag.prepare([atmosphere_provider: {NRLMSISE00, atm}], s)
  {:ok, product} = AtmosphericDrag.evidence(p, state)
  t = epoch.seconds_since_j2000
  {_, dr, dv, _} = AtmosphericDrag.partials(p, t, state.position_km, state.velocity_km_s, nil, [])

  relative = fn actual, ref ->
    norm = fn v -> :math.sqrt(Enum.sum(Enum.map(v, &(&1 * &1)))) end
    norm.(Enum.zip_with(actual, ref, &-/2)) / norm.(ref)
  end

  air_error = relative.(Tuple.to_list(product.atmosphere_velocity_km_s), air)
  IO.inspect(air_error, label: "#{date} air velocity relative residual")

  for {offset, matrix} <- [{0, dr}, {3, dv}] do
    expected = rows |> Enum.chunk_every(6) |> Enum.flat_map(&Enum.slice(&1, offset, 3))
    error = relative.(Tuple.to_list(matrix), expected)
    IO.inspect(error, label: "#{date} local Jacobian offset #{offset} relative residual")
    if error > 1.0e-4, do: raise("drag Jacobian mismatch")
  end

  reference = Path.join(__DIR__, date <> ".csv")

  ref =
    for line <- File.read!(reference) |> String.split("\n", trim: true), into: %{} do
      [mode, t | values] = String.split(line, ",")

      {{mode, String.to_integer(t)},
       Enum.map(values, fn value ->
         {x, ""} = Float.parse(value)
         x
       end)}
    end

  {us, {:ok, arc}} = :timer.tc(fn -> Numerical.propagate(s, forces, integrator) end)
  [_ | samples] = arc.states
  endpoint = fn st -> Tuple.to_list(st.position_km) ++ Tuple.to_list(st.velocity_km_s) end

  IO.inspect({date, us, arc.assumptions.controller.stats, endpoint.(List.last(samples))},
    label: "state"
  )

  for {st, day} <- Enum.with_index(samples, 1) do
    expected = Map.fetch!(ref, {"drag", day})

    diff =
      Vector3.norm(Vector3.subtract(st.position_km, expected |> Enum.take(3) |> List.to_tuple()))

    if day == 3 and diff >= 1.0e-5, do: raise("three-day endpoint exceeds 1 cm")
    IO.puts("#{date} day #{day} position residual #{diff * 1000} m")
  end

  if date == "2024-05-10" do
    short = %{s | duration_s: 86400}

    [drag, vacuum] =
      for force <- [forces, gravity] do
        {:ok, out} = Numerical.propagate_variational(short, force, integrator, [])
        List.last(out.stm)
      end

    norm = fn v -> :math.sqrt(Enum.sum(Enum.map(v, &(&1 * &1)))) end
    absolute = Enum.drop(Map.fetch!(ref, {"drag", 1}), 6)

    IO.inspect(norm.(Enum.zip_with(drag, absolute, &-/2)) / norm.(absolute),
      label: "full STM relative residual"
    )

    oracle =
      Enum.zip_with(Enum.drop(ref[{"drag", 1}], 6), Enum.drop(ref[{"vacuum", 1}], 6), &-/2)
      |> Enum.take(18)

    predicted = Enum.zip_with(drag, vacuum, &-/2) |> Enum.take(18)
    residual = norm.(Enum.zip_with(oracle, predicted, &-/2)) / norm.(oracle)
    IO.inspect(residual, label: "drag differential STM")
    if residual >= 1.0e-4, do: raise("one-day differential STM exceeds tolerance")
  end
end
