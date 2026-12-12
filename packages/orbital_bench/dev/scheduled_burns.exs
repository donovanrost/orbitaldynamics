# From orbital_astro, use ERL_FLAGS="+S 1:1" mix run <script>.
alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector}
alias Orbital.Foundation.Maneuver.ImpulsiveBurn
alias Orbital.Astro.{Scenario, Propagators.Numerical}
alias Numerical.{DOP853, Gravity}

defmodule BurnTiming do
  def median(label, reps, fun) do
    fun.()

    values =
      for _ <- 1..9 do
        :erlang.garbage_collect()
        {us, _} = :timer.tc(fn -> for _ <- 1..reps, do: fun.() end)
        us / reps
      end

    IO.puts("#{label},#{Enum.at(Enum.sort(values), 4)}")
  end
end

epoch = Epoch.new!(0.0, :tdb)
state = StateVector.new!({7000, 0, 0}, {0, 7.5, 0.5}, epoch, Frame.earth_inertial_j2000())
sc = Spacecraft.new!(:sat, 50.0, propellant_mass_kg: 50.0)

s =
  Scenario.new!(:orbit, sc, state,
    central_body: CentralBody.earth(),
    duration_s: 3600,
    output_step_s: 60
  )

forces = [{Gravity, [degree: 2]}]
integrator = {DOP853, []}
run = fn scenario -> {:ok, _} = Numerical.propagate(scenario, forces, integrator) end

stm = fn scenario ->
  {:ok, _} = Numerical.propagate_variational(scenario, forces, integrator, [])
end

BurnTiming.median("hour_state_us", 30, fn -> run.(s) end)
BurnTiming.median("hour_stm_us", 8, fn -> stm.(s) end)

if System.get_env("BASELINE_ONLY") != "1" do
  for n <- [0, 1, 10, 100] do
    burns =
      for i <- 1..n//1,
          do: ImpulsiveBurn.new!(i, Epoch.shift(epoch, 86400 * i / (n + 1)), {0, 0.0001, 0}, :rtn)

    day = %{s | duration_s: 86400, output_step_s: 3600, maneuvers: burns}
    BurnTiming.median("day_impulses_#{n}_us", 3, fn -> run.(day) end)
  end

  for axes <- [:inertial, :vnc] do
    burn =
      Orbital.Foundation.Maneuver.FiniteBurn.new!(:finite, epoch, 3600, 1.0, 300, {1, 1, 1}, axes)

    arc = %{s | maneuvers: [burn]}
    BurnTiming.median("hour_#{axes}_us", 10, fn -> run.(arc) end)
    BurnTiming.median("hour_#{axes}_stm_us", 4, fn -> stm.(arc) end)
    {:ok, p} = Orbital.Astro.Propagators.ManeuverPlan.compile(arc)
    [{_, event} | _] = p.events

    for {label, r, v, base} <- [
          {:state, state.position_km, state.velocity_km_s, fn _, _, _ -> {0, 0, 0} end},
          {:stm, [state.position_km | elem(Numerical.Variational.initial(0), 0)],
           [state.velocity_km_s | elem(Numerical.Variational.initial(0), 1)],
           fn _, rs, _ -> List.duplicate({0, 0, 0}, length(rs)) end}
        ] do
      rhs = Orbital.Astro.Propagators.BurnDynamics.segment(base, event.after, [])
      BurnTiming.median("thrust_stage_#{axes}_#{label}_us", 10000, fn -> rhs.(100, r, v) end)
    end
  end

  burns = [ImpulsiveBurn.new!(:trim, Epoch.shift(epoch, 40), {0, 0.01, 0}, :vnc)]
  short = %{s | duration_s: 120, output_step_s: 120}
  cfg = %{scenario: short, forces: forces, integrator: integrator}
  plan = %{maneuvers: burns, wet_mass_kg: 100, dry_mass_kg: 50}
  jobs = List.duplicate({0, 0, 0, 2}, 1024)
  opts = [plans: [plan], plan_indices: List.duplicate(0, 1024)]

  BurnTiming.median("fleet_1024_us", 1, fn ->
    {:ok, rows} =
      Numerical.propagate_many(Numerical.descriptor(short), [cfg], [state], jobs, opts)

    true = Enum.all?(rows, &match?({:ok, _}, &1))
  end)

  BurnTiming.median("scalar_1024_us", 1, fn ->
    for _ <- jobs, do: run.(%{short | maneuvers: burns})
  end)
end
