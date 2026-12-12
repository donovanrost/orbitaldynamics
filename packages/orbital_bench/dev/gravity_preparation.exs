# From orbital_astro, ERL_FLAGS="+S 1:1" mix run ../orbital_bench/dev/gravity_preparation.exs
alias Orbital.Astro.{Scenario, ForceModels.GravityField, Propagators.Numerical}
alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector}

Code.require_file(
  "../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/synthetic.exs",
  __DIR__
)

e = Epoch.new!(0, :tai)

s =
  Scenario.new!(
    :orb,
    Spacecraft.new!(:sat, 100),
    StateVector.new!({6800, 0, 0}, {0, 7.5, 0}, e, Frame.earth_inertial_j2000()),
    duration_s: 60,
    output_step_s: 60
  )

desc = Numerical.descriptor(s)

median = fn f, reps ->
  f.()

  Enum.map(1..5, fn _ ->
    elem(:timer.tc(fn -> Enum.each(1..reps, fn _ -> f.() end) end), 0) / reps
  end)
  |> Enum.sort()
  |> Enum.at(2)
end

row = fn field, i ->
  %{
    scenario: s,
    forces: [{GravityField, [field: field, body_frame: {:uniform_rotation, e, i * 0.01, 0}]}],
    integrator: {Numerical.DOP853, []}
  }
end

run = fn rows, mode ->
  work = for i <- 0..(length(rows) - 1), do: {0, i, 0, 1}
  opts = if mode == :partials, do: [outputs: [:state, :stm]], else: []
  {:ok, items} = Numerical.propagate_many(desc, rows, [s.initial_state], work, opts)
  true = Enum.all?(items, &match?({:ok, _}, &1))
end

for n <- [2, 8, 20, 70, 120, 180, 360] do
  {:ok, f} = GravityField.Coefficients.parse(SyntheticGravity.gfc(n), degree: n)

  for mode <- [:acceleration, :partials] do
    build = fn -> GravityField.prepare_field(f, outputs: mode) end
    {:ok, prepared} = build.()
    rows = [row.(prepared, 0)]

    IO.inspect(
      {n, mode, :build_us, median.(build, 1), :first_sample_us,
       median.(fn -> run.(rows, mode) end, 50)}
    )

    if n == 70 and mode == :partials do
      fleet = for i <- 1..64, do: row.(prepared, i)
      IO.inspect({:fleet64_us, median.(fn -> run.(fleet, mode) end, 10)})
    end
  end
end
