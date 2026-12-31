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

Mix builds the mandatory [host corrector](../../docs/rust.md#maneuver-targeting)
with Rust 1.91 or later. Each requested point runs through the existing
Elixir propagation and goal callbacks. A rejected trial can therefore call
a custom observable again. Keep callbacks deterministic. Metrics count
successful evaluations, including non-improving ones. Timing stays outside
the plan. Restart a lost solve from its original problem and options.
Station-keeping checkpoints apply between cycles.

See the [standalone injection example](../../examples/maneuver_targeting_consumer/README.md)
for the same solver driven by a two-body model and independently checked mass.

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

Mix builds the shared targeting and [budget binding](../../docs/rust.md#maneuver-budget-replay).
The [Cargo example](../../examples/maneuver_budget_consumer/README.md) replays a
simulated transfer without the ground runtime. Each budget is one immutable
request. Retry it in full after worker loss. Computed numeric fields use
binary64, so an integer debit may appear as `1.0`. Keep integer inputs and
intermediates within 2^53 for exact conversion. The original allocation is
preserved. Overflow gives an indexed `:invalid_quantity` and invalid mass
bounds give `:invalid_system`.

Supply entries in mission order. Use independent plans covering disjoint burns. Each solved plan can contain earlier scheduled burns. Finite rows charge the commanded duration at the compiled flow and require the planned initial mass within the greater of 1 g and one part per million. A stale finite plan returns `{:error, {:stale_finite_plan, index}}`. A conflicting engine identity, thrust or Isp returns `:engine_mismatch` with the zero-based entry index. Impulsive rows reprice the commanded velocity change at the current mass and report the offset from the planned mass. The signed difference from the impulsive seed stays in the plan evidence. Explicit finite-burn loss allocations can accompany an ideal impulsive estimate.

Allocations accept a single Δv in m/s, `count` × `each_m_s`, an annual rate × years, or a direct `propellant_kg` debit. Apply a sourced `count_factor`, `delta_v_fraction` or `propellant_fraction` once to the corresponding quantity. A propellant fraction applies after conversion from Δv to kilograms and is recorded separately as `margin_propellant_kg`. Thruster impulse accumulates across modes by physical unit. A finite firing supplies its actual duration. Impulse and allocation durations are equivalent times inferred from propellant and flow. MIB and maximum continuous firing checks require an actual firing. A positive `window_s` supplies a duty averaging interval shared by burns within that entry and reset at the next entry. On tank exhaustion the budget records the rejected demand, shortfall and remaining capacity, then stops. Feasible rows with exceeded hardware limits record the charged mass and failed check. Accounting continues after each hardware violation. The ordered `failures` list identifies every failed row through exhaustion or mission end.

The ESA Earth Observation guideline doubles the expected CAM count, applies 15% to the final controlled re-entry burn, and illustrates residual and gauging reserves of 1% and 2% of maximum tank load. Its Annex A phase table gives 32.5, 38.4 and 223 m/s. The fixture uses the unrounded final-burn margin, a reverse-derived initial load and a synthetic aligned set for the forward calculation. EOL rounds to the published 90 kg. Using the published phase starting masses of 826 and 842.6 kg in the Annex A equations gives 15.79 and 12.99 kg for OP and BOL. The table gives 16.6 and 14.9 kg. The stated 730 kg dry mass already includes system margins. The sequential fixture gives 12.97 kg for BOL because it carries forward the calculated OP value. [ESA EOP-ΦMP/2019-07-2155, §§4–5 and Annex A](https://eopro.esa.int/wp-content/uploads/2020/10/Guidelines-for-DeltaV-and-propellant-budget-computation.pdf)

ESA science assessment guidance gives 5% for accurately calculated maneuvers and 100% for non-analytically derived orbit maintenance and attitude control. Choose margins for the study's regime and cite them in the inputs. These examples illustrate the arithmetic and carry no compliance assessment. [ESA SRE-PA/2011.097, R-DV-11 through R-DV-13](https://sci.esa.int/documents/34375/36249/1567260131067-Margin_philosophy_for_science_assessment_studies_1.3.pdf)

On an Apple M1 with OTP 29 and Elixir 1.20.4, warm median time to compile the example design was 1.14 ms and a cached mode lookup took 0.029 µs. See the [paired budget measurements](../../docs/rust.md#maneuver-budget-replay) for complete validated reports. Reproduce from this package with `MIX_ENV=test mix run ../orbital_bench/dev/maneuver_design/budget.exs`.

On the same 7,000 km finite J2-and-drag transfer (100 N, 300 s), median setup time across eight warm runs changed from 45 to 57.5 µs when supplying the engine. Median solve time was 119.43 ms before and 118.65 ms after. The propagation kernel is identical in both measurements.

## Multi-cycle station keeping

`StationKeeping.run/5` takes a burn-free `Problem`, a compiled propulsion system, its mode name, a policy and controller options. Set the analysis horizon on the scenario. The scenario's initial wet mass must fit within the compiled pool. The controller protects the pool floor and uses the mode's fixed Isp for both targeting and replay.

```elixir
alias Orbital.ManeuverDesign.{Budget, StationKeeping}
policy = {StationKeeping.Altitude, %{band_km: {6777.8, 6778.5}}}
{:ok, run} = StationKeeping.run(problem, system, "bol", policy)
{:ok, budget} = Budget.evaluate(system, [
  %{"plan" => run.plan, "mode" => "bol", "phase" => "operations", "category" => "drag makeup"}
])
```

| Policy | Inputs and control law |
| --- | --- |
| `Altitude` | Supply a mean semimajor-axis band in km. The trigger forecasts its lower boundary. The default antipodal tangential pair targets 85% of the distance from lower to upper bound and preserves the unburned mean eccentricity projected on the first burn line. Set `:target_fraction`, select `burn_form: :single`, or supply a near-circular equinoctial `target_e: {ex, ey}` for the pair. Optional `:radius_bounds_km` apply to osculating radius. |
| `GroundTrack` | Supply `:reference_epoch`, `:reference_longitude_rad`, `:nodal_period_s`, integer `:revolutions` and `:days`, `:half_width_rad` and `:body_frame`. The policy locates ascending nodes, measures slot error against the supplied repeat geometry, and targets the mean semimajor-axis change that puts the next longitude parabola's turning point inside the opposite edge. |
| `Geo` | Supply `:longitude_rad`, `:half_width_rad`, `:body_frame` and `:eccentricity_target`. A numerical eccentricity target sets the radius of the Sun-pointing eccentricity circle. `:free` leaves eccentricity unconstrained apart from canceling the first-order eccentricity kick of drag-free drift correction. The N-S policy targets the equinoctial plane vector using one normal impulse with adjustable epoch. The latitude half-width defaults to the longitude half-width. Set `:cycle_s`, `:latitude_half_width_rad`, `:margin_rad`, `:east_west` and `:north_south` as needed. |

Use DOP853 with the scenario's forces. Earth-fixed policies accept the gravity model's uniform-rotation or IERS body frame. Each prediction uses a bounded dense coast. Monitoring and targeting use matching trapezoid means over one revolution with 32 subdivisions by default. The LEO band crossing is refined on the sliding mean to 0.1 ms. The default lead and settling time are each one period. `:min_spacing_s` applies between burns, including members of a pair. `:min_delta_v_km_s` sets the correction deadband. An unaffordable pair debits zero propellant. The separate geographic and radial excursion report samples at period/32, refines sampled extrema with 24 ternary iterations and refines bracketed boundaries. These checks resolve features at their sampling cadence.

With `cycles: k` a run can return `{:paused, checkpoint, metrics}` after k cycles. Pass the checkpoint back through `checkpoint: checkpoint` with the original problem, system and policy. It binds the committed trajectory and decisions to the initial conditions, integrator, force identities, operating point and controller settings. A completed result contains native replayable burns, a JSON plan and separate timing counters. Inspect the termination and excursions before using the annualized costs. Rates use elapsed simulated time and a 365.25-day year. Plans can terminate on limits or targeting failure.

For a near-circular orbit a tangential impulse changes semimajor axis by approximately 2a Δv/V and eccentricity along its radius by 2 Δv/V. Opposite tangential impulses can therefore independently adjust the sum (semimajor axis) and difference (eccentricity). The GEO fixed-phase pair adds one radial control for the perpendicular eccentricity component. At each opportunity the GEO controller coasts if the unburned geographic peak, including one revolution for the next alignment and a turning-point reserve, fits the longitude box with its margin. A numerical eccentricity target also requires each sampled daily mean eccentricity vector to stay within `:eccentricity_tolerance` (default 10⁻⁶) of the moving target. For free eccentricity the longitude test suffices. Skipped opportunities report their predicted and realised peaks. When a free-eccentricity orbit requires correction, the policy reverses its drift toward the opposite usable edge. A constant longitude acceleration α over cycle T requires a mean angular span |α|T²/8. The controller evaluates both possible orders of the antipodal impulses against a full-force coast. It minimises the largest predicted geographic error and reserves the periodic turning-point amplitude at the next opportunity. Each E-W row records the equivalent initial mean longitude at the pair midpoint, the vertex and endpoint of the mean quadratic, the predicted geographic peak and the peak measured between consecutive control opportunities. The latter includes any intervening N-S burn. The default cycle is 14 days. Over 180 days at 35°E the seven- and fourteen-day cycles peaked at 0.02453° and 0.04849°. The old endpoint-only fit peaked at 0.049° during the second seven-day cycle. A fourteen-day trial with eccentricity target 0.00015 reached 0.074° in steady operation during days 114–124. The former span criterion classified that cycle as feasible. It applied a forward-window mean at the decision epoch and omitted the longitude change between the two impulses. [ITU-R S.484-3, Annex 1](https://www.itu.int/dms_pubrec/itu-r/rec/s/R-REC-S.484-3-199203-I%21%21PDF-E.pdf)

### Station-keeping verification

- In circular 400 and 500 km cases, the compensated impulse totals agreed with the integrated along-track drag to 0.001%. The rotating-air estimate πρ(Cd A/m)a Vrel²/V per revolution agreed to 0.16%. The comparison removes the endpoint orbital-energy change. With synthetic quiet and active NRLMSISE-00 forecast rows the mean density ratio was 8.35 and the compensated drag costs were 5.96 and 49.76 m/s/year.
- Over 180 days at 35°, 75° and 165°E, GEO longitude and latitude stayed within ±0.05° on a 600 s replay. The initial spacecraft mass was 50 kg, SRP area 0.5 m² and reflectivity coefficient 1.3. The synthetic Earth angle places the initial inertial radius over each slot. DE440 supplies the Sun and Moon at the fixture epoch, so the relative Earth–sky phase is synthetic. The reference uses degree/order 4 GOCE gravity, DE440 Sun and Moon, and cannonball SRP. Isolating tesseral drift after capture gave 1.888, 0.0035 and 0.206 m/s/year respectively. The independent seven-day coast estimates a|α|T/3 at 1.865, 0.013 and 0.214 m/s/year. The 180-day ledger counts skipped opportunities and excludes the first 14 days of capture. Absolute cost errors at the near-equilibrium slots were 0.0091 and 0.0083 m/s/year, leaving 0.0909 and 0.0917 m/s/year of headroom under the 0.1 m/s/year floor. The signed accelerations were +4.206×10⁻¹⁵, −2.838×10⁻¹⁷ and +4.831×10⁻¹⁶ rad/s².
- A 27-day average of the uncontrolled inclination vector separates the secular plane change from the lunar-month oscillation. Over matched windows, with projected endpoint inventory accounted for, its N-S estimate was 44.73 m/s against 45.24 m/s of impulses (1.16%). The 180-day combined plan at 35°E used 48.43 m/s/year for N-S. For isolated SRP the first-order forced eccentricity is 1.5 P☉ Cr (A/m)/(V n☉). Clamping eccentricity to zero cost 1.213 m/s/year more than tracking the forced circle. For each strategy the first-order pair costs max(|S|, |D|), where S and D are the signed sum and difference of its tangential seeds. Summing after capture gives an incremental 1.222 m/s/year, within the 5% gate. The annual circular-orbit estimate with mean solar projection is 0.958πV eₙ = 1.338 m/s/year. [ESA SDC4 paper 72](https://conference.sdo.esoc.esa.int/proceedings/sdc4/paper/72/SDC4-paper72.pdf)
- Doubling window subdivisions to 64 preserved all 18 LEO and 30 GEO burns on the replay cases. Maximum epoch changes were 0.052 s at LEO and 17.42 s at GEO. Total cost changed by less than 0.000002 m/s in both cases.
- Orekit 13.1.7 independently replayed 90 days at GEO and 30 days at LEO. Its 300 s GEO samples gave maximum absolute longitude and latitude errors of 0.02453° and 0.03502°. Its one-revolution LEO mean semimajor axis spanned 6,777.853–6,778.345 km. The checked CSV files include positions at each burn and the horizon, followed by the extrema.

Run `MIX_ENV=test mix run ../orbital_bench/dev/maneuver_design/station_drag_verification.exs` and `station_geo_verification.exs` from this package to repeat the analytic checks. To regenerate each Orekit CSV, set `STATION_PLAN` to a scratch filename and run `station_keeping.exs geo 90 35` or `station_keeping.exs leo 30 0` using the same command prefix. This writes a JSON plan and a sibling CSV of RTN impulses. Compile `test/fixtures/StationReplay.java` alongside the evidence package's `orekit_13_1_7_gravity_field/GravityReference.java` with the pinned 13.1.7 jars. Run `StationReplay geo DE440_DATA GRAVITY_DIR BURNS.csv` (or `leo`) and save stdout as the corresponding replay fixture. The data directory supplies the native DE440 binary and UTC history. The gravity directory supplies `goce20.gfc`. Tests read the checked fixtures offline.

Warm medians across three 365-day runs on Apple M1, in seconds. The bare column uses the same initial state, force model and integrator for a burn-free coast. Targeting includes design setup and the corrector's variational propagations.

| Reference | Wall | Bare | State propagation | Targeting | Observation | Cycles / corrector evaluations |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| LEO J2 + native NRLMSISE-00 | 32.11 | 15.29 | 25.36 | 5.81 | 0.94 | 366 / 160 |
| GEO 4×4 + DE440 + SRP | 7.55 | 1.12 | 4.12 | 3.19 | 0.24 | 68 / 146 |
| GEO 8×8 + DE440 + SRP | 8.86 | 1.36 | 4.93 | 3.70 | 0.23 | 68 / 146 |

The state-only semimajor-axis observation took 0.19 µs, versus 2.48 µs for its value and gradient. GEO forecasts cover 855 days per committed year because a burn invalidates the remaining forecast. Retaining dense output and replaying accepted burns also add propagation work. Excluding targeting, the simulations took 1.7× (LEO) and 3.9× (4×4 GEO) the bare coast time. The fleet measurement used eight distinct 30-day J2 plus exponential-drag cases. One worker took 7.76 s and four took 2.26 s, with identical costs for each spacecraft.

Use `station_performance.exs msis 365 4`, `geo 365 4`, `geo 365 8` or `fleet 30 4` with the benchmark command prefix above. For native drag, set `MSIS_NIF` to the built Rust library path without its extension. `STATION_SUBDIVISIONS` selects the window resolution for the plan generator. The one-year GEO benchmark begins on 2025-12-31 so that the supplied DE440 excerpt covers every evaluation.
