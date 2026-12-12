# From orbital_astro, after building native/gravity_field/build:
# ERL_FLAGS="+S 1:1" mix run ../orbital_bench/dev/gravity_field.exs
alias Orbital.Astro.{Scenario, EarthOrientation.Timeline}
alias Orbital.Astro.Propagators.Numerical
alias Orbital.Astro.Propagators.Numerical.{DOP853, Gravity}
alias Orbital.Astro.ForceModels.GravityField
alias GravityField.{Coefficients, Native}
alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector}

Code.require_file(
  "../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/synthetic.exs",
  __DIR__
)

defmodule GravityTiming do
  def us(fun, reps \\ 1) do
    fun.()

    samples =
      for _ <- 1..3 do
        {us, _} = :timer.tc(fn -> Enum.each(1..reps, fn _ -> fun.() end) end)
        us / reps
      end

    Enum.at(Enum.sort(samples), 1)
  end

  def orbit(s, forces, solver, false), do: Numerical.propagate(s, forces, solver)
  def orbit(s, forces, solver, true), do: Numerical.propagate_variational(s, forces, solver, [])
end

:ok = Native.load("native/gravity_field/target/release/liborbital_gravity_field")
epoch = Epoch.new!(10000, :tai)
r = {6778.137, 100.0, 51.0}
state = StateVector.new!(r, {-0.3, 7.6, 0.81}, epoch, Frame.earth_inertial_j2000())

s =
  Scenario.new!(:orbit, Spacecraft.new!(:sat, 100.0), state,
    duration_s: 86400,
    output_step_s: 900
  )

uniform = {:uniform_rotation, epoch, 0.0, 7.292115e-5}
solver = {DOP853, [abs_position_km: 1.0e-7, abs_velocity_km_s: 1.0e-10, rel: 1.0e-12]}
{:ok, timeline} = Timeline.prepare(:nominal, epoch, %{epoch | seconds_since_j2000: 100_000})

IO.inspect(
  {:timeline_rotation_us,
   GravityTiming.us(fn -> Timeline.rotation_at(timeline, epoch, state.frame) end, 1000)}
)

IO.inspect(
  {:uniform_rotation_us,
   GravityTiming.us(
     fn ->
       Orbital.Astro.EarthOrientation.Matrix.rz(
         7.292115e-5 * (state.epoch.seconds_since_j2000 - 5000)
       )
     end,
     10000
   )}
)

for degree <- [2, 8, 20, 70, 120, 180, 360] do
  {:ok, f} = Coefficients.parse(SyntheticGravity.gfc(degree), degree: degree)

  for backend <- [:elixir, :native] do
    opts = [field: f, body_frame: uniform, backend: backend]
    {:ok, p} = GravityField.prepare(opts, s)
    reps = max(2, div(300_000, degree * degree))
    measure = fn fun -> GravityTiming.us(fun, reps) end
    a = measure.(fn -> p.module.acceleration(p.kernel, r) end)
    h = measure.(fn -> p.module.partials(p.kernel, r) end)

    prepare_bind = fn ->
      {:ok, [{:ok, _}]} =
        Numerical.propagate_many(
          Numerical.descriptor(s),
          [%{scenario: s, forces: [{GravityField, opts}], integrator: solver}],
          [state],
          [{0, 0, 0, 1}]
        )
    end

    IO.inspect({:field_us, degree, backend, a, h, GravityTiming.us(prepare_bind)})

    if degree in [20, 70] do
      for stm <- [false, true] do
        run = fn ->
          {:ok, out} = GravityTiming.orbit(s, [{GravityField, opts}], solver, stm)
          out
        end

        out = run.()
        traj = if stm, do: out.trajectory, else: out

        IO.inspect(
          {:day_us, degree, backend, stm, GravityTiming.us(run),
           traj.assumptions.controller.stats}
        )
      end
    end

    if degree == 70 do
      states = for i <- 0..3, do: %{state | position_km: put_elem(r, 0, elem(r, 0) + 150 * i)}

      config = %{
        scenario: %{s | duration_s: 7200},
        forces: [{GravityField, opts}],
        integrator: solver
      }

      run = fn ->
        {:ok, items} =
          Numerical.propagate_many(
            Numerical.descriptor(s),
            [config],
            states,
            for(i <- 0..3, do: {i, 0, 0, 9}),
            outputs: [:state, :stm]
          )

        true = Enum.all?(items, fn {:ok, item} -> length(item.stm) == 9 end)
        items
      end

      IO.inspect({:fleet_us, backend, GravityTiming.us(run), :erlang.external_size(run.())})
    end
  end
end

body = CentralBody.earth()
src = "2 0 #{-body.j2 / :math.sqrt(5)} 0\n"

{:ok, f} =
  Coefficients.parse(src,
    format: :nga,
    degree: 2,
    order: 0,
    modelname: "J2",
    tide_system: :unknown,
    mu_km3_s2: body.mu_km3_s2,
    radius_km: body.equatorial_radius_km
  )

for {tag, mod, opts} <- [
      {:preset, Gravity, [degree: 2]},
      {:field, GravityField, [field: f, body_frame: uniform]}
    ] do
  {:ok, p} = mod.prepare(opts, s)

  IO.inspect(
    {:j2, tag, GravityTiming.us(fn -> mod.acceleration(p, 10000, r, nil, nil) end, 10000),
     GravityTiming.us(fn ->
       {:ok, _} = Numerical.propagate(%{s | duration_s: 3600}, [{mod, opts}], solver)
     end)}
  )
end

for stm <- [false, true],
    do:
      IO.inspect(
        {:j2_day_us, stm,
         GravityTiming.us(fn ->
           {:ok, _} = GravityTiming.orbit(s, [{Gravity, [degree: 2]}], solver, stm)
         end)}
      )
