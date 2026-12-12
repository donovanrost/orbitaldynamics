# Maneuver design

`Orbital.ManeuverDesign.solve/2` adjusts scheduled spacecraft burns until each scalar goal meets its tolerance. The result contains native burn structs, a JSON-ready `maneuver_design_plan.v1` artifact, iteration history and separate runtime metrics. The package uses the numerical propagator and the CCSDS impulse adapter.

## Near-circular orbit transfer

Given an `Orbital.Astro.Scenario` starting in a near-circular orbit with semimajor axis below 7,100 km, allow enough scenario duration for the transfer and the observation window. The seed uses the initial osculating semimajor axis. The circular approximations accept eccentricity through 0.02, limiting the seed’s radial excursion about that axis to 2%. The corrector uses the actual Cartesian state throughout.

```elixir
alias Orbital.Astro.Propagators.Numerical.{DOP853, Gravity}
alias Orbital.ManeuverDesign
alias ManeuverDesign.{Designs, Plan, Problem}

base = Problem.new(scenario, [{Gravity, [degree: 2]}], {DOP853, [max_step_s: 60]})
{:ok, problem} = Designs.raising(base, 7100)
{:ok, result} = ManeuverDesign.solve(problem)
result.plan["goals"]
{:ok, burns} = Plan.replay(result.plan, scenario.initial_state.frame)
{:ok, blocks} = Plan.opm_blocks(result, %{"TIME_SYSTEM" => "TDB", "REF_FRAME" => "EME2000"})
```

Use OPM metadata matching the scenario's epoch scale and frame. Impulse blocks with an Isp carry the propagated mass change. Native finite-burn records carry the steering axes, direction, duration, thrust and Isp needed for replay. Serialization converts atom identifiers to strings.

| Design | Inputs and terminal condition |
| --- | --- |
| `raising/3` | Target circular radius in km. The Hohmann seed uses two transverse impulses. Supplying `:intermediate_radius` inserts the third impulse for a bi-elliptic transfer. Arrival targets are semimajor axis and both eccentricity-vector components. |
| `raising/3` with `finite: true, engine: point` | Converts the impulse seed to centered constant-thrust VNC burns with sequential rocket-equation mass depletion. Reserve enough `:departure` lead time for the first ignition. The result includes the impulsive seed cost and corrected cost difference. |
| `phase_at/4` | Absolute true longitude in radians at an elapsed deadline. After the restoration impulse, target the requested longitude and the base scenario’s reference orbit’s averaged a/ex/ey over the window starting at the deadline. |
| `phase_return/4` | Signed true-longitude gain relative to a propagation of the original schedule in the caller’s force model. The seed chooses an integer revolution count and fixes the restoration time at the return to the departure location. Phase is sampled one microsecond into the outgoing coast. The averaged shape targets use that same reference trajectory. Both phasing seeds choose the lowest-cost feasible revolution count before the deadline and reject orbits crossing the supplied `:minimum_radius` (default body equatorial radius). |
| `maintenance/5` | Burn time, averaging window and target semimajor axis in km. Solves a single transverse drag-makeup impulse. |
| `plane_change/4` | Target inclination and ascending-node longitude in radians. The seed changes velocity at a common node, preserving circular speed. Correction varies the epoch, transverse impulse and normal impulse to achieve window-mean inclination-vector components and the reference mean a. Under nodal precession these components specify the orientation averaged across that window. |

For successive maintenance decisions, retain the solved schedule on the next base scenario. Each solve adjusts only the newly named burn.

```elixir
{plans, _base} =
  Enum.map_reduce([{"first", 100.0}, {"second", 6400.0}], base, fn {id, t}, base ->
    {:ok, problem} = Designs.maintenance(base, t, {t + 10, 5550, 32}, 6780.0,
      id: id, engine: point)
    {:ok, result} = ManeuverDesign.solve(problem)
    {result.plan, %{base | scenario: %{base.scenario | maneuvers: result.burns}}}
  end)
```

## Controls and observations

Custom problems set `problem.controls`, `problem.goals` and `problem.scenario.maneuvers`. A `Control` has `burn_id`, `parameter`, `lower`, `upper`, positive `scale` and positive `max_step`. Impulse controls are `:dv_1..3` (km/s) and `:epoch` (elapsed seconds). Finite controls are `:start`, `:duration` (seconds), `:thrust` (N) and dimensionless `:point_u`, `:point_v`. The pointing chart adds two orthogonal offsets to the original unit direction in the burn axes. The propagator differentiates normalization. Each adjusted pointing direction uses three physical sensitivity columns, shared between the two offsets. A problem can select up to 16 physical columns.

A goal such as `%{at: 4200.0, quantity: :radius, target: 7000.0, tolerance: 1.0e-4}` samples elapsed seconds strictly after all adjustable burns. Built-ins are `:x, :y, :z, :vx, :vy, :vz, :radius, :a, :ex, :ey, :hx, :hy, :longitude, :u, :inclination, :raan`. Element gradients use forward differentiation of the Cartesian vector equations. Angle residuals are wrapped to (−π, π]. True longitude and equinoctial vectors work on circular equatorial orbits in the prograde chart. The retrograde pole requires a different chart. Classical node-based angles and the inclination gradient require a defined node. Implement the `Goal.value_gradient/3` callback for a custom `{module, argument}` quantity and set `angular: true` for periodic residuals.

A `window: {start, duration, subdivisions}` goal uses a fixed composite-trapezoidal time average. Omitting subdivisions uses 32. Averaging applies to `:a, :ex, :ey, :hx, :hy`. Transfer constructors fix the window from the seed's target-orbit period. Use `:average_period_s` to pin an independently measured period. Select `averaged: false` for osculating arrival goals. Phasing and plane-change constructors sample the base scenario once at the identical epochs, preserving its previously scheduled burns. A full-period average suppresses first-order periodic zonal terms. Drag and nonperiodic forcing make the result depend on the chosen interval. Brouwer–Lyddane and SGP4/Kozai use separate mean-element definitions.

## Correction and verification

Each evaluation propagates one state and its maneuver-parameter columns at the union of goal epochs. The same quadrature weights combine values and gradients. A column-pivoted QR solve with reorthogonalization works in tolerance-scaled residual and control coordinates. Factoring the transpose gives minimum-norm corrections for wide systems. Outward controls at active bounds are frozen and the remaining system is solved again. The smallest-to-largest pivot ratio records numerical conditioning at each correction. A backtracking line search retries infeasible schedules and requires a decrease in squared residual. Failure returns `{:error, %{reason: reason, history: rows}}`. Minimum total Δv would require a cost objective and optimality conditions on this Jacobian. Event-defined goals would also need the event-time derivative.

Tests compare two-body costs to the vis-viva, phasing-period and common-node formulas. Six J2-and-drag transfers with ±8 m/s departure perturbations and ±30 s arrival-time shifts all converged in three corrections. Refining two drag-makeup windows from 32 to 64 subdivisions changed the achieved mean semimajor axes by +3.73 cm and −1.57 cm. For a 6,778 to 7,000 km two-body transfer, doubling thrust from 100 to 200 to 400 N reduced the extra finite-burn Δv from 5.24e−9 to 1.31e−9 to 3.28e−10 km/s. The same circular shape and osculating arrival tolerances were used throughout.

For the 7,000 km J2 transfer, the default 5,828.52 s window yielded an average a 0.48 m higher than the ten-window average. The same argument of latitude recurred after 5,810.87 s. Averaging over that measured period reduced a by 4.84 m. The goal tolerance applies to the declared window. Keeping it fixed makes candidates comparable and permits analytic derivatives with the same quadrature weights.

Starting 777 s into a J2 + drag arc, both phasing designs achieved a shift of 0.08 rad relative to an independently propagated burn-free reference. Ten revolutions later the absolute-deadline and integer-return designs had phase errors of −2.75e−5 and −6.17e−6 rad, respectively (−2.75e−6 and −6.17e−7 rad/rev). A plane change achieved the requested mean i/Ω of 0.48/0.10 rad in its insertion window. Ten revolutions later the window means were 0.4799985/0.0195895 rad. The node drift agreed with the first-order J2 secular prediction within 5e−4 rad.

The independent finite-burn replay uses Orekit 13.1.7, J2, atmospheric drag and a 100 kg initial mass. The corrector chose a duration of 195.523484876 s for a target semimajor axis of 6,820 km at 1,800 s. The fixture includes the independently propagated Cartesian state and mass. To regenerate, compile `test/fixtures/TargetReplay.java` alongside the existing `BurnReference.java` with the pinned jars in the evidence package's `orekit_13_1_7_j2_drag_envelope/dependencies.lock`. Run `TargetReplay 195.52348487604937` and capture stdout.

## Performance

Warm median of five solves on an Apple M1. Time is in milliseconds. A correction count of zero means the analytic seed already meets every tolerance.

| Problem | Corrections | Design setup | Solve | One seed variational arc | Non-propagation share of solve |
| --- | ---: | ---: | ---: | ---: | ---: |
| J2 + drag raising, averaged | 2 | 0.04 | 73.6 | 23.3 | 3.0% |
| Two-body bi-elliptic | 0 | 0.01 | 9.1 | 9.0 | 0.7% |
| J2 + drag finite raising, averaged | 2 | 0.04 | 117.5 | 37.4 | 2.3% |
| J2 + drag absolute phasing | 6 | 4.09 | 458.4 | 57.2 | 1.4% |
| J2 + drag return phasing | 3 | 3.70 | 184.5 | 45.1 | 1.6% |
| J2 + drag makeup | 2 | 0.03 | 42.2 | 15.7 | 1.0% |
| J2 + drag plane change | 3 | 1.52 | 73.5 | 17.4 | 2.4% |

One batch of 100 independently perturbed J2 + drag transfers took 7.15 s sequentially and 1.92 s with four workers. All used two corrections. Reproduce from this package with `MIX_ENV=test mix run ../orbital_bench/dev/maneuver_design/measure.exs`. Run package tests from the repository root with `tools/test --jobs 1 orbital_maneuver_design`.

The circular maneuver seeds follow Vallado, *Fundamentals of Astrodynamics and Applications*, 4th ed., ch. 6, and Curtis, *Orbital Mechanics for Engineering Students*, ch. 6. The distinction between maneuver controls and achieved conditions follows [GMAT Target](https://documentation.help/GMAT/Target.html).

## Mission Δv budget

Use a compiled [propulsion system](../orbital_propulsion/README.md) for both maneuver design and budget evaluation. Supply `engine: point` for mass-consuming impulses and add `finite: true` to seed a finite raising maneuver.

```elixir
alias Orbital.ManeuverDesign.Budget
entries = [
  %{"mode" => "bol", "phase" => "BOL", "category" => "raising", "plan" => result.plan},
  %{"mode" => "op", "phase" => "OP", "category" => "drag makeup",
    "rate_m_s_per_year" => 2.0, "years" => 5, "source" => "Lifetime study, nominal solar cycle"},
  %{"mode" => "eol", "phase" => "EOL", "category" => "final controlled reentry",
    "delta_v_m_s" => 65.9, "source" => "Disposal analysis",
    "margin" => %{"kind" => "delta_v_fraction", "value" => 0.15, "source" => "ESA EOP §4.7"}}
]
{:ok, report} = Budget.evaluate(system, entries)
report["remaining_delta_v_m_s"]
```

Supply entries in mission order. Use independent plans covering disjoint burns. Each solved plan can contain earlier scheduled burns. Finite rows charge the commanded duration at the compiled flow and require the planned initial mass within the greater of 1 g and one part per million. A stale finite plan returns `{:error, {:stale_finite_plan, index}}`. A conflicting engine identity, thrust or Isp returns `:engine_mismatch` with the zero-based entry index. Impulsive rows reprice the commanded velocity change at the current mass and report the offset from the planned mass. The signed difference from the impulsive seed stays in the plan evidence. Explicit finite-burn loss allocations can accompany an ideal impulsive estimate.

Allocations accept a single Δv in m/s, `count` × `each_m_s`, an annual rate × years, or a direct `propellant_kg` debit. Apply a sourced `count_factor`, `delta_v_fraction` or `propellant_fraction` once to the corresponding quantity. A propellant fraction applies after conversion from Δv to kilograms and is recorded separately as `margin_propellant_kg`. Thruster impulse accumulates across modes by physical unit. A finite firing supplies its actual duration. Impulse and allocation durations are equivalent times inferred from propellant and flow. MIB and maximum continuous firing checks require an actual firing. A positive `window_s` supplies a duty averaging interval. On tank exhaustion the budget records the rejected demand, shortfall and remaining capacity, then stops. Feasible rows with exceeded hardware limits record the charged mass and failed check. Accounting continues after each hardware violation. The ordered `failures` list identifies every failed row through exhaustion or mission end.

The ESA Earth Observation guideline doubles the expected CAM count, applies 15% to the final controlled re-entry burn, and illustrates residual and gauging reserves of 1% and 2% of maximum tank load. Its Annex A phase table gives 32.5, 38.4 and 223 m/s. The fixture uses the unrounded final-burn margin, a reverse-derived initial load and a synthetic aligned set for the forward calculation. EOL rounds to the published 90 kg. OP and BOL calculate to 15.79 and 12.97 kg against the published 16.6 and 14.9 kg. [ESA EOP-ΦMP/2019-07-2155, §§4–5 and Annex A](https://eopro.esa.int/wp-content/uploads/2020/10/Guidelines-for-DeltaV-and-propellant-budget-computation.pdf)

ESA science assessment guidance gives 5% for accurately calculated maneuvers and 100% for non-analytically derived orbit maintenance and attitude control. Choose margins for the study's regime and cite them in the inputs. These examples illustrate the arithmetic and carry no compliance assessment. [ESA SRE-PA/2011.097, R-DV-11 through R-DV-13](https://sci.esa.int/documents/34375/36249/1567260131067-Margin_philosophy_for_science_assessment_studies_1.3.pdf)

On an Apple M1 with OTP 29 and Elixir 1.20.4, warm median time to compile the example design was 1.14 ms and a cached mode lookup took 0.029 µs. A complete validated report took 0.417 ms for 20 allocation rows and 18.32 ms for 1,000, each firing four units. Reproduce from this package with `MIX_ENV=test mix run ../orbital_bench/dev/maneuver_design/budget.exs`.

On the same 7,000 km finite J2-and-drag transfer (100 N, 300 s), median setup time across eight warm runs changed from 45 to 57.5 µs when supplying the engine. Median solve time was 119.43 ms before and 118.65 ms after. The propagation kernel is identical in both measurements.
