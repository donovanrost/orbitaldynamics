# Maneuver design

`Orbital.ManeuverDesign.solve/2` adjusts scheduled spacecraft burns until each scalar goal meets its tolerance. The result contains native burn structs, a JSON-ready `maneuver_design_plan.v1` artifact, iteration history and separate runtime metrics. The package uses the numerical propagator and the CCSDS impulse adapter.

## Circular-orbit transfer

Given an `Orbital.Astro.Scenario` starting on a circular orbit below 7,100 km geocentric radius, allow enough scenario duration for the transfer and the observation window.

```elixir
alias Orbital.Astro.Propagators.Numerical.{DOP853, Gravity}
alias Orbital.ManeuverDesign
alias ManeuverDesign.{Designs, Plan, Problem}

base = Problem.new(scenario, [{Gravity, [degree: 2]}], {DOP853, [max_step_s: 60]})
{:ok, problem} = Designs.raising(base, 7100, isp_s: 300)
{:ok, result} = ManeuverDesign.solve(problem)
result.plan["goals"]
{:ok, burns} = Plan.replay(result.plan, scenario.initial_state.frame)
{:ok, blocks} = Plan.opm_blocks(result, %{"TIME_SYSTEM" => "TDB", "REF_FRAME" => "EME2000"})
```

Use OPM metadata matching the scenario's epoch scale and frame. Impulse blocks with an Isp carry the propagated mass change. Native finite-burn records carry the steering axes, direction, duration, thrust and Isp needed for replay. Serialization converts atom identifiers to strings.

| Design | Inputs and terminal condition |
| --- | --- |
| `raising/3` | Target circular radius in km. The Hohmann seed uses two transverse impulses. Supplying `:intermediate_radius` inserts the third impulse for a bi-elliptic transfer. Arrival targets are semimajor axis and both eccentricity-vector components. |
| `raising/3` with `:thrust_n` and `:isp_s` | Converts the impulse seed to centered constant-thrust VNC burns with sequential rocket-equation mass depletion. Reserve enough `:departure` lead time for the first ignition. The result includes the impulsive seed cost and corrected cost difference. |
| `phase_at/4` | Absolute true longitude in radians at an elapsed deadline. The spacecraft returns to its original circular orbit and coasts to the deadline. |
| `phase_return/4` | Signed phase gain relative to the original circular coast. The seed chooses an integer revolution count and fixes the restoration time at the return to the departure location. Goals are sampled one microsecond into the outgoing coast with the corresponding longitude advance. Both phasing seeds choose the lowest-cost feasible revolution count before the deadline and reject orbits crossing the supplied `:minimum_radius` (default body equatorial radius). |
| `maintenance/5` | Burn time, averaging window and target semimajor axis in km. Solves a single transverse drag-makeup impulse. |
| `plane_change/4` | Target inclination and ascending-node longitude in radians. The seed changes velocity at a common node, preserving circular speed. Correction varies the epoch and two in-plane/transverse-to-plane velocity components. |

For successive maintenance decisions, retain the solved schedule on the next base scenario. Each solve adjusts only the newly named burn.

```elixir
{plans, _base} =
  Enum.map_reduce([{"first", 100.0}, {"second", 6400.0}], base, fn {id, t}, base ->
    {:ok, problem} = Designs.maintenance(base, t, {t + 10, 5550, 32}, 6780.0,
      id: id, isp_s: 300)
    {:ok, result} = ManeuverDesign.solve(problem)
    {result.plan, %{base | scenario: %{base.scenario | maneuvers: result.burns}}}
  end)
```

## Controls and observations

Custom problems set `problem.controls`, `problem.goals` and `problem.scenario.maneuvers`. A `Control` has `burn_id`, `parameter`, `lower`, `upper`, positive `scale` and positive `max_step`. Impulse controls are `:dv_1..3` (km/s) and `:epoch` (elapsed seconds). Finite controls are `:start`, `:duration` (seconds), `:thrust` (N) and dimensionless `:point_u`, `:point_v`. The pointing chart adds two orthogonal offsets to the original unit direction in the burn axes. The propagator differentiates normalization. Each adjusted pointing direction uses three physical sensitivity columns, shared between the two offsets. A problem can select up to 16 physical columns.

A goal such as `%{at: 4200.0, quantity: :radius, target: 7000.0, tolerance: 1.0e-4}` samples elapsed seconds strictly after all adjustable burns. Built-ins are `:x, :y, :z, :vx, :vy, :vz, :radius, :a, :ex, :ey, :hx, :hy, :longitude, :u, :inclination, :raan`. Element gradients use forward differentiation of the Cartesian vector equations. Angle residuals are wrapped to (−π, π]. True longitude and equinoctial vectors work on circular equatorial orbits in the prograde chart. The retrograde pole requires a different chart. Classical node-based angles and the inclination gradient require a defined node. Implement the `Goal.value_gradient/3` callback for a custom `{module, argument}` quantity and set `angular: true` for periodic residuals.

A `window: {start, duration, subdivisions}` goal uses a fixed composite-trapezoidal time average. Omitting subdivisions uses 32. Averaging applies to `:a, :ex, :ey, :hx, :hy`. Transfer constructors fix the window from the seed's target-orbit period. Select `averaged: false` for osculating arrival goals. A full-period average suppresses first-order periodic zonal terms. Drag and nonperiodic forcing make the result depend on the chosen interval. Brouwer–Lyddane and SGP4/Kozai use separate mean-element definitions.

## Correction and verification

Each evaluation propagates one state and its maneuver-parameter columns at the union of goal epochs. The same quadrature weights combine values and gradients. A column-pivoted QR solve with reorthogonalization works in tolerance-scaled residual and control coordinates. Factoring the transpose gives minimum-norm corrections for wide systems. Outward controls at active bounds are frozen and the remaining system is solved again. A backtracking line search retries infeasible schedules and requires a decrease in squared residual. Failure returns `{:error, %{reason: reason, history: rows}}`. Minimum total Δv would require a cost objective and optimality conditions on this Jacobian. Event-defined goals would also need the event-time derivative.

Tests compare two-body costs to the vis-viva, phasing-period and common-node formulas. Six J2-and-drag transfers with ±8 m/s departure perturbations and ±30 s arrival-time shifts all converged in three corrections. Refining two drag-makeup windows from 32 to 64 subdivisions changed the achieved mean semimajor axes by +3.73 cm and −1.57 cm. For a 6,778 to 7,000 km two-body transfer, doubling thrust from 100 to 200 to 400 N reduced the extra finite-burn Δv from 5.24e−9 to 1.31e−9 to 3.28e−10 km/s. The same circular shape and osculating arrival tolerances were used throughout.

The independent finite-burn replay uses Orekit 13.1.7, J2, atmospheric drag and a 100 kg initial mass. The corrector chose a duration of 195.523484876 s for a target semimajor axis of 6,820 km at 1,800 s. The fixture includes the independently propagated Cartesian state and mass. To regenerate, compile `test/fixtures/TargetReplay.java` alongside the existing `BurnReference.java` with the pinned jars in the evidence package's `orekit_13_1_7_j2_drag_envelope/dependencies.lock`. Run `TargetReplay 195.52348487604937` and capture stdout.

## Performance

Warm median of five solves on an Apple M1. Time is in milliseconds. A correction count of zero means the analytic seed already meets every tolerance.

| Problem | Corrections | Solve | One seed variational arc | Non-propagation share |
| --- | ---: | ---: | ---: | ---: |
| J2 + drag raising, averaged | 2 | 71.5 | 24.2 | 3.0% |
| Two-body bi-elliptic | 0 | 8.8 | 8.6 | 0.7% |
| J2 + drag finite raising, averaged | 2 | 117.5 | 38.3 | 2.3% |
| Two-body absolute phasing | 0 | 13.8 | 13.5 | 0.6% |
| Two-body return phasing | 0 | 14.4 | 14.4 | 0.6% |
| J2 + drag makeup | 2 | 41.4 | 13.9 | 1.0% |
| J2 + drag plane change | 2 | 10.1 | 3.2 | 1.1% |

One batch of 100 independently perturbed J2 + drag transfers took 7.14 s sequentially and 2.04 s with four workers. All used two corrections. Reproduce from this package with `MIX_ENV=test mix run ../orbital_bench/dev/maneuver_design/measure.exs`. Run package tests from the repository root with `tools/test --jobs 1 orbital_maneuver_design`.

The circular maneuver seeds follow Vallado, *Fundamentals of Astrodynamics and Applications*, 4th ed., ch. 6, and Curtis, *Orbital Mechanics for Engineering Students*, ch. 6. The distinction between maneuver controls and achieved conditions follows [GMAT Target](https://documentation.help/GMAT/Target.html).
