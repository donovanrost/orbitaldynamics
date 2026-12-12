# From packages/orbital_maneuver_design: MIX_ENV=test mix run ../orbital_bench/dev/maneuver_design/measure.exs
alias Orbital.ManeuverDesign, as: MD
alias MD.{Cases, Designs, Problem, Goal}
alias Orbital.Astro.Propagators.Numerical
alias Orbital.Astro.Propagators.Numerical.Gravity
alias Orbital.Astro.ForceModels.AtmosphericDrag

base = Cases.base()
full = Cases.base(forces: [{Gravity, [degree: 2]}, {AtmosphericDrag, []}])

{:ok, reference} = Numerical.propagate_at(full.scenario, full.forces, full.integrator, [14000])
{:ok, nominal, _} = Goal.value_gradient(hd(reference.states), :longitude, full.mu)

engine = Cases.engine(100)
cases = [
  raising: fn -> Designs.raising(full, 7000) end,
  bi_elliptic: fn -> Designs.raising(base, 7100, intermediate_radius: 8100, averaged: false) end,
  finite: fn -> Designs.raising(full, 7000, finite: true, engine: engine) end,
  absolute_phase: fn -> Designs.phase_at(full, nominal + 0.08, 14000) end,
  return_phase: fn -> Designs.phase_return(full, 0.08, 14000) end,
  makeup: fn -> Designs.maintenance(full, 100, {120, 5550}, 6780) end,
  plane: fn -> Designs.plane_change(full, 0.48, 0.1) end
]

for {name, create} <- cases do
  {:ok, p} = create.()
  {:ok, _} = MD.solve(p)

  rows =
    for _ <- 1..5 do
      {design_us, {:ok, p}} = :timer.tc(create)
      {:ok, ctx, x} = Problem.prepare(p)
      {:ok, ev} = Problem.evaluate(ctx, x)
      {:ok, sol} = MD.solve(p)
      m = sol.metrics

      {m.wall_us, design_us, ev.propagation_us, 100 * (1 - m.propagation_us / m.wall_us),
       length(sol.history) - 1}
    end

  IO.inspect(Enum.at(Enum.sort(rows), 2),
    label: "#{name} (solve us, design us, one variational us, non-propagation %, steps)"
  )
end

{:ok, p} = Designs.raising(full, 7000)

problems =
  for i <- 0..99 do
    [a, b] = p.scenario.maneuvers
    {r, t, n} = a.delta_v_km_s
    a = %{a | delta_v_km_s: {r, t + (i - 49.5) * 0.0001, n}}
    %{p | scenario: %{p.scenario | maneuvers: [a, b]}}
  end

run = fn p ->
  {:ok, result} = MD.solve(p)
  length(result.history) - 1
end

{sequential, iterations} = :timer.tc(fn -> Enum.map(problems, run) end)

{concurrent, results} =
  :timer.tc(fn ->
    problems
    |> Task.async_stream(run, max_concurrency: 4, timeout: :infinity)
    |> Enum.map(fn {:ok, n} -> n end)
  end)

true = results == iterations

IO.inspect({sequential, concurrent, Enum.frequencies(results)},
  label: "100 J2+drag transfers (sequential us, four workers us, step counts)"
)
