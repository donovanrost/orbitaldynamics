# From orbital_astro: ERL_FLAGS="+S 1:1" mix run ../orbital_bench/dev/third_body.exs
alias Orbital.Astro.{Environment.Ephemeris, Environment.EphemerisTime, Scenario}
alias Orbital.Astro.ForceModels.{Force, GravityField, ThirdBody}
alias Orbital.Astro.Propagators.Numerical
alias Numerical.{DOP853, Gravity, Packed}
alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, Vector3}

Code.require_file(
  "../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/synthetic.exs",
  __DIR__
)

defmodule ThirdBodyTiming do
  def median(label, reps, fun) do
    fun.()

    times =
      for _ <- 1..5 do
        :erlang.garbage_collect()
        {time, _} = :timer.tc(fn -> Enum.each(1..reps, fn _ -> fun.() end) end)
        time / reps
      end

    IO.inspect({label, Enum.at(Enum.sort(times), 2)}, charlists: :as_lists)
  end
end

epoch = Epoch.new!(820_497_600, :tdb)
t = Epoch.to_seconds(epoch)
r = {6778.137, 100.0, 51.0}
v = {-0.3, 7.6, 0.81}
state = StateVector.new!(r, v, epoch, Frame.earth_inertial_j2000())

s =
  Scenario.new!(:bench, Spacecraft.new!(:sat, 100), state, duration_s: 3600, output_step_s: 3600)

{:ok, k} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")

build = fn ->
  for {body, gm} <- [{:sun, 132_712_440_041.27942}, {:moon, 4902.8001184575496}] do
    {:ok, pos} =
      Ephemeris.prepare(k, body, :earth, {epoch, Epoch.add(epoch, 365 * 86400 - 1)},
        axes: :eci_j2000,
        outputs: :position
      )

    {pos, gm, "NAIF gm_de440.tpc"}
  end
end

measure = &ThirdBodyTiming.median/3
measure.(:prepare_year_us, 5, build)
[sun, moon] = bodies = build.()
sm = {ThirdBody, bodies}
window = {epoch, Epoch.add(epoch, 365 * 86400 - 1)}

[analytic_sun, analytic_moon] =
  for {mod, {_, gm, label}} <-
        Enum.zip(
          [Orbital.Astro.Environment.AnalyticSun, Orbital.Astro.Environment.AnalyticMoon],
          bodies
        ) do
    {:ok, h} = mod.prepare(window, outputs: :position)
    {h, gm, label}
  end

{:ok, field} = GravityField.Coefficients.parse(SyntheticGravity.gfc(70), degree: 70)
:ok = GravityField.Native.load("native/gravity_field/target/release/liborbital_gravity_field")

fields =
  for backend <- [:elixir, :native],
      do:
        {backend,
         {GravityField,
          [
            backend: backend,
            field: field,
            body_frame: {:uniform_rotation, epoch, 0.0, 7.292115e-5}
          ]}}

for {name, gravity} <- [{:point, {Gravity, []}}, {:j2, {Gravity, [degree: 2]}}] ++ fields,
    {label, selected} <- [
      {:off, []},
      {:sun, [sun]},
      {:moon, [moon]},
      {:both, bodies},
      {:analytic_moon, [analytic_moon]},
      {:analytic_both, [analytic_sun, analytic_moon]}
    ] do
  specs = [gravity] ++ if(selected == [], do: [], else: [{ThirdBody, selected}])
  {:ok, p} = Force.prepare_all(specs, s, :acceleration)
  rhs = Force.compile(p)

  measure.({:rhs_us, name, label}, if(name in [:point, :j2], do: 10000, else: 500), fn ->
    rhs.(t, r, v)
  end)
end

{pos, gm, _} = sun
source = Ephemeris.position(pos, t)
measure.(:battin_us, 100_000, fn -> ThirdBody.Kernel.evaluate(gm, source, r, false) end)

measure.(:direct_us, 100_000, fn ->
  d = Vector3.subtract(source, r)
  d2 = Vector3.dot(d, d)
  s2 = Vector3.dot(source, source)

  Vector3.subtract(
    Vector3.scale(d, gm / (d2 * :math.sqrt(d2))),
    Vector3.scale(source, gm / (s2 * :math.sqrt(s2)))
  )
end)

for scale <- [:tdb, :tai, :utc],
    do: measure.({:tdb_map_us, scale}, 100_000, fn -> EphemerisTime.tdb(t, scale) end)

solver = {DOP853, []}

for seconds <- [3600, 86400], extras <- [[], [sm]], stm <- [false, true] do
  sc = %{s | duration_s: seconds, output_step_s: seconds}
  forces = [{Gravity, [degree: 2]} | extras]

  run = fn ->
    if stm do
      {:ok, out} = Numerical.propagate_variational(sc, forces, solver, [])
      out.trajectory
    else
      {:ok, tr} = Numerical.propagate(sc, forces, solver)
      tr
    end
  end

  stats = run.().assumptions.controller.stats
  measure.({:orbit_us, seconds, extras != [], stm, stats.stage_rhs}, 3, run)
end

row = fn sc, forces -> %{scenario: sc, forces: forces, integrator: solver} end
short = %{s | duration_s: 60, output_step_s: 60}
desc = Numerical.descriptor(short)
{:ok, bytes, jobs} = Packed.encode(desc, [state], List.duplicate({0, 0, 0, 2}, 1024))

for extras <- [[], [sm]] do
  configs = [row.(short, [{Gravity, [degree: 2]} | extras])]

  measure.({:packed_1024_us, extras != []}, 1, fn ->
    {:ok, wire} = Packed.propagate_many(desc, configs, bytes, jobs)
    true = wire.status == :binary.copy(<<1>>, 1024)
  end)
end

for shared <- [true, false] do
  measure.({:configure_64_us, shared}, 1, fn ->
    configs =
      for _ <- 1..64, do: row.(short, [{ThirdBody, if(shared, do: bodies, else: build.())}])

    {:ok, _} = Numerical.propagate_many(desc, configs, [state], [{0, 0, 0, 1}])
  end)
end

{:ok, p} = ThirdBody.prepare(bodies, s)

measure.(:compact_binding_hash_us, 10000, fn ->
  :crypto.hash(:sha256, :erlang.term_to_binary(ThirdBody.binding(p), [:deterministic]))
end)
