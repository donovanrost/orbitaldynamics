alias Orbital.ManeuverDesign.{Goal, StationCases, StationKeeping}
alias Orbital.Astro.Propagators.Numerical
alias Orbital.Astro.ForceModels.AtmosphericDrag
alias Orbital.Foundation.Vector3

results =
  for {kind, r, flux} <- [
        {"leo", 6778.1363, 125},
        {"leo", 6878.1363, 125},
        {"msis", 6778.1363, 75},
        {"msis", 6778.1363, 190}
      ] do
    {b, s, p} = StationCases.build(kind, 14, 0, radius: r, flux: flux)
    b = %{b | forces: [{Numerical.Gravity, []}, List.last(b.forces)]}
    {:ok, sol} = StationKeeping.run(b, s, "bol", p)
    period = 2 * :math.pi() * :math.sqrt(r * r * r / b.mu)
    dt = period / 16
    times = for i <- 0..trunc(b.scenario.duration_s / dt), do: i * dt

    {:ok, arc} =
      Numerical.propagate_at(%{b.scenario | maneuvers: sol.burns}, b.forces, b.integrator, times)

    {_, opts} = List.last(b.forces)

    densities =
      Enum.map(arc.states, fn state ->
        mass =
          Enum.reduce_while(sol.plan["burns"], 50.0, fn row, m ->
            if row["epoch_s"] <= state.epoch.seconds_since_j2000,
              do: {:cont, row["mass_after_kg"]},
              else: {:halt, m}
          end)

        sc = %{
          b.scenario.spacecraft
          | propellant_mass_kg: mass - b.scenario.spacecraft.dry_mass_kg
        }

        {:ok, f} = AtmosphericDrag.evaluate(state, sc, b.scenario.central_body, opts)
        v = state.velocity_km_s
        {-Vector3.dot(f.acceleration_km_s2, v) / Vector3.norm(v), f.density_kg_m3}
      end)

    integral =
      Enum.chunk_every(densities, 2, 1, :discard)
      |> Enum.sum_by(fn [{x, _}, {y, _}] -> dt * (x + y) / 2 end)

    density = Enum.sum_by(densities, &elem(&1, 1)) / length(densities)
    last = List.last(arc.states)
    {:ok, a} = Goal.value(last, :a, b.mu)
    speed = :math.sqrt(b.mu / r)
    inventory = speed * (a - r) / (2 * r)
    cost = sol.plan["total_delta_v_km_s"] - inventory
    mass = (50 + sol.checkpoint.mass) / 2

    analytic =
      0.5 * 3.89e-12 * :math.exp(-(r - 6778.1363) / 60) * 0.2 * 2.2 / mass * 1000 *
        :math.pow(speed - 7.292115e-5 * r, 2) * List.last(times)

    if abs(cost / integral - 1) > 0.02, do: raise("drag integral disagrees with makeup")

    if kind == "leo" and abs(cost / analytic - 1) > 0.05,
      do: raise("rotating-atmosphere estimate outside tolerance")

    IO.inspect(
      {kind, r, flux, sol.plan["termination"], length(sol.burns), cost / integral,
       cost / analytic, density, cost * 1000 * 31_557_600 / List.last(times)}
    )

    {density, cost}
  end

[_, _, {quiet_density, quiet_cost}, {active_density, active_cost}] = results
true = active_density > quiet_density and active_cost > quiet_cost
IO.inspect({:activity_ratios, active_density / quiet_density, active_cost / quiet_cost})
