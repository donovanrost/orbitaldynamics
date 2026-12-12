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
[file | groups] = System.argv()
{:ok, input} = ReferenceData.ingest(:celestrak_sw_csv, File.read!(file), source: "CelesTrak")
{:ok, weather} = MsisWeather.prepare(input)

date = "2024-05-10"
height = 400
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
s = Scenario.new!(:leo, craft, state, duration_s: 86_400, output_step_s: 86400)
{:ok, timeline} = Timeline.prepare(:nominal, epoch, Epoch.shift(epoch, 86_400))

alias Orbital.Astro.ForceModels.{Force, GravityField}
alias Numerical.Variational

Code.require_file(
  "../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/synthetic.exs",
  __DIR__
)

:ok = GravityField.Native.load("native/gravity_field/target/release/liborbital_gravity_field")
:ok = NRLMSISE00.Native.load("native/msis/target/release/liborbital_msis")
{:ok, field} = GravityField.Coefficients.parse(SyntheticGravity.gfc(70), degree: 70)

median = fn reps, fun ->
  fun.()

  times =
    for _ <- 1..3 do
      {us, _} = :timer.tc(fn -> Enum.each(1..reps, fn _ -> fun.() end) end)
      us / reps
    end

  Enum.at(Enum.sort(times), 1)
end

t = epoch.seconds_since_j2000
r = state.position_km
v = state.velocity_km_s
frame = {:iers, timeline}

solver =
  {Numerical.DOP853,
   [max_step_s: 120, rel: 1.0e-9, abs_position_km: 1.0e-7, abs_velocity_km_s: 1.0e-10]}

gravities = [
  j2: {Numerical.Gravity, [degree: 2]},
  native70: {GravityField, [field: field, body_frame: frame, backend: :native]},
  elixir70: {GravityField, [field: field, body_frame: frame, backend: :elixir]}
]

if groups == [] or "kernel" in groups do
  exp = Orbital.Astro.Environment.ExponentialAtmosphereProvider
  params = exp.parameters(exp.capabilities())

  IO.inspect(median.(100_000, fn -> exp.density_at_altitude(400.0, params) end),
    label: "exponential density us"
  )

  {:ok, {f, c, ap}} = MsisWeather.model_inputs(weather, t)

  for mod <- [NRLMSISE00, NRLMSISE00.Native] do
    IO.inspect({mod, median.(8192, fn -> mod.density(131, 0, 400, 0, 0, 12, c, f, ap, 400) end)},
      label: "density us"
    )
  end

  IO.inspect(
    median.(100_000, fn ->
      Orbital.Foundation.Ellipsoid.from_cartesian(Orbital.Foundation.Ellipsoid.wgs84(), r)
    end),
    label: "geodetic us"
  )

  IO.inspect(median.(100_000, fn -> MsisWeather.model_inputs(weather, t) end),
    label: "weather lookup us"
  )

  IO.inspect(median.(1, fn -> MsisWeather.prepare(input) end), label: "prepare SW-All us")
end

for {name, gravity} <- gravities,
    groups == [] or Atom.to_string(name) in groups,
    backend <- [:exponential, :elixir, :native],
    stm <- [false, true] do
  drag =
    if backend == :exponential,
      do: {AtmosphericDrag, []},
      else:
        {AtmosphericDrag,
         [
           atmosphere_provider:
             {NRLMSISE00, [weather: weather, body_frame: frame, backend: backend]}
         ]}

  specs = [gravity, drag]
  {:ok, p} = Force.prepare_all(specs, s)

  rhs =
    if stm do
      {:ok, f, _} = Variational.compile(p, [], :analytic)
      {rs, vs} = Variational.initial(0)
      fn -> f.(t, [r | rs], [v | vs]) end
    else
      f = Force.compile(p)
      fn -> f.(t, r, v) end
    end

  IO.inspect({name, backend, stm, median.(300, rhs)}, label: "RHS us")

  run = fn ->
    {:ok, output} =
      if stm,
        do: Numerical.propagate_variational(s, specs, solver, []),
        else: Numerical.propagate(s, specs, solver)

    arc = if stm, do: output.trajectory, else: output
    arc.assumptions.controller.stats
  end

  IO.inspect({name, backend, stm, median.(1, run), run.()}, label: "day us")
end

if "fleet" in groups do
  config = fn table ->
    opts = [atmosphere_provider: {NRLMSISE00, [weather: table, body_frame: frame]}]
    {:ok, p} = AtmosphericDrag.prepare(opts, s)
    true = :erts_debug.same(table, elem(p.atmosphere.state, 0))
  end

  for rebuild <- [false, true] do
    time =
      median.(1, fn ->
        for _ <- 1..64 do
          table =
            if rebuild do
              {:ok, rebuilt} = MsisWeather.prepare(input)
              rebuilt
            else
              weather
            end

          config.(table)
        end
      end)

    IO.inspect({rebuild, time}, label: "64 configurations us")
  end
end

if groups == [] or "sharing" in groups do
  gravity = Keyword.fetch!(gravities, :native70)

  drag =
    {AtmosphericDrag,
     [atmosphere_provider: {NRLMSISE00, [weather: weather, body_frame: frame, backend: :native]}]}

  {:ok, prepared} = Force.prepare_all([gravity, drag], s, :acceleration)
  shared = Force.compile(prepared)
  [gravity_rhs, drag_rhs] = Enum.map(prepared, &Force.compile([&1]))
  separate = fn -> Orbital.Foundation.Vector3.add(gravity_rhs.(t, r, v), drag_rhs.(t, r, v)) end
  true = separate.() === shared.(t, r, v)

  IO.inspect({median.(2048, fn -> shared.(t, r, v) end), median.(2048, separate)},
    label: "shared and separate orientation RHS us"
  )
end
