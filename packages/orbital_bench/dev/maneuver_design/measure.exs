# From packages/orbital_maneuver_design: MIX_ENV=test mix run ../orbital_bench/dev/maneuver_design/measure.exs
alias Orbital.ManeuverDesign, as: MD
alias MD.{Cases, Designs, Problem}
alias Orbital.Astro.Propagators.Numerical.Gravity
alias Orbital.Astro.ForceModels.AtmosphericDrag

base = Cases.base()
full = Cases.base(forces: [{Gravity, [degree: 2]}, {AtmosphericDrag, []}])

cases = [
  raising: Designs.raising(full, 7000),
  bi_elliptic: Designs.raising(base, 7100, intermediate_radius: 8100, averaged: false),
  finite: Designs.raising(full, 7000, thrust_n: 100, isp_s: 300),
  absolute_phase: Designs.phase_at(base, 1, 14000),
  return_phase: Designs.phase_return(base, 0.08, 14000),
  makeup: Designs.maintenance(full, 100, {120, 5550}, 6780),
  plane: Designs.plane_change(full, 0.48, 0.1)
]

for {name, {:ok, p}} <- cases do
  {:ok, _} = MD.solve(p)
  {:ok, ctx, x} = Problem.prepare(p)

  rows =
    for _ <- 1..5 do
      {:ok, ev} = Problem.evaluate(ctx, x)
      {:ok, sol} = MD.solve(p)
      m = sol.metrics

      {m.wall_us, ev.propagation_us, 100 * (1 - m.propagation_us / m.wall_us),
       length(sol.history) - 1}
    end

  IO.inspect(Enum.at(Enum.sort(rows), 2),
    label: "#{name} (wall us, one variational us, non-propagation %, steps)"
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
