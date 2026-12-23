# Orbital deployment

`Orbital.Deployment.study!/2` assigns a released cluster to constellation slots, compares deadlines
and replays the selected schedules in Earth J2000. The output is a JSON-safe `deployment_study.v1`
map. This is a near-circular LEO design study. A completed simulation can still miss its target.

## A four-spacecraft study

Run in `iex -S mix` from this package. All input keys are strings.

```elixir
low = %{"area_m2" => 0.03, "drag_coefficient" => 2.2}
high = %{"area_m2" => 0.30, "drag_coefficient" => 2.2}

craft = for i <- 1..4 do
  %{"id" => "sat-#{i}", "mass_kg" => 5, "low" => low, "high" => high}
end

plane = %{"raan_deg" => 0, "phases_deg" => [0, 2, 4, 6]}
shell = %{"id" => "leo", "type" => "planes", "altitude_km" => 450,
          "inclination_deg" => 53, "planes" => [plane]}

study = %{
  "strategy" => "drag", "epoch_s" => 631108800,
  "design" => %{"shells" => [shell]}, "craft" => craft,
  "release" => %{"altitude_km" => 450, "phase_deg" => 0, "raan_deg" => 0},
  "deadlines_s" => [864000], "refine_s" => 0, "forecast" => "moderate",
  "actual_bands" => ["low", "high"], "replan_epochs_s" => [216000, 518400]
}

report = Orbital.Deployment.study!(study)
Enum.map(report["replays"], &Map.take(&1, ["variant", "status", "max_phase_error_deg"]))
```

For a propulsive comparison, replace the high mode with specific impulse and a budget.
Include the release altitude in the grid to allow an immediate zero-cost arrival there.

```elixir
vehicles = Enum.map(craft, fn v ->
  v |> Map.delete("high") |> Map.merge(%{"isp_s" => 220, "capacity_m_s" => 50})
end)

powered = study |> Map.drop(["actual_bands", "replan_epochs_s"])
  |> Map.merge(%{"strategy" => "propulsive", "craft" => vehicles,
                 "drift_altitudes_km" => [440, 449, 450, 451, 460],
                 "deadlines_s" => [86400, 432000, 864000]})
Orbital.Deployment.study!(powered)["trade"]
```

## Inputs and outputs

- `design` uses [the constellation generator](../orbital_astro/lib/orbital/astro/constellation.ex).
  Supply `sun_direction` as a three-component inertial vector for local-time planes. The solar year is
  365.2422 days. Optional `slots` lists active `[shell_id, plane_index, slot_index]` triples
  (zero-based). Canonical rank order and missing slots are preserved. Select one class, one craft per
  selected slot, with mean inclination between 0.1° and 179.9°. Drag requires a single target node.
- `epoch_s` is UTC calendar seconds from J2000 noon. Mean release uses altitude above Earth's
  equatorial radius and nodal phase and RAAN in degrees. Craft may add `altitude_offset_km`,
  `phase_offset_deg` and `node_offset_deg`. Alternatively give `release` as `position_km` and
  `velocity_km_s` arrays, with optional per-craft `release_s` (0–86400) and `rtn_m_s` vector.
  The dispenser coasts to each event under J2. Each released vehicle coasts from its impulse to
  the last release, the start of the study and the target epoch. No separation or drag check covers
  that prelude. Osculating eccentricity must be at most 0.01, inclination within 0.2° of class and
  estimated mean inclination within 0.05°. The solver holds inclination fixed.
- Mass is wet mass. Each drag mode specifies effective area and coefficient. For propulsion, give
  exactly one of `capacity_m_s` and `propellant_kg`. The rocket equation uses 9.80665 m/s².
  `objective` defaults to `delta_v` for propulsion. Use `time` for minimum makespan. Drag always
  minimizes time. Deadlines are positive seconds up to one year. The mean `floor_km` defaults to 200.
- `forecast` defaults to moderate. Each band is a name or a constant
  `[previous_F10.7, centered_F10.7, daily_Ap]` triple. Low, moderate and high use 65/65/0,
  140/140/15 and 250/250/45 from [ECSS-E-ST-10-04C Rev.1, Table 6-3](https://ecss.nl/wp-content/uploads/2020/07/ECSS-E-ST-10-04C-Rev.1%2815June2020%29.pdf).
  The forecast is always replayed first. Extra actual bands reuse the selected plan. No network
  data, weather files, winds, navigation noise or attitude slew model enter the calculation.
- `trade` lists grid feasibility and totals per deadline. `fleet` and `craft` describe the selected
  solution. Replay metrics are keyed by craft ID in each run. Times are elapsed seconds from the
  reported epoch. Phase and node errors wrap into [−180°,180°). Relative quantities use the first
  craft as reference. Altitude loss is initial minus final mean radius and may be negative. For propulsive plans,
  `drift_decay_km` isolates the predicted coast loss before the return transfer.
  `infeasible` means no matching on this grid. Refine the drift heights, windows or deadlines.
- Separation uses numerical positions every `sample_s` (600 by default) from `grace_s` (default 0)
  through last arrival, including interval ends. Keep at most 65,000 sample intervals.
  `min_separation_km` defaults to zero. A violation invalidates that replay after assignment.
  Sampling can miss close approaches. No avoidance optimization or post-arrival station keeping
  is performed. Top-level status follows the nominal open-loop replay. Inspect each actual band
  separately. A null minimum means there was no pair or no sample after grace.
- Pass `replay: false` for planning only without a separation constraint. Select `backend: :elixir`
  or `:native` (default native if already loaded, otherwise Elixir). For controlled comparisons
  set `"j2" => false` or, for propulsion, `"drag" => false`. The canonical design still resolves
  its class inclination and slots through the same generator.

## Planner and verification

Mean radius is the time average over an ascending-node period. Phase is elapsed nodal time in
degrees. A gravity-only coast to two successive ascending crossings estimates those quantities
and extrapolates the node to the measurement epoch. The calibrated nodal frequency is split into
Kepler and secular J2 terms scaling as a^(-3/2) and a^(-7/2). Node rate scales as a^(-7/2)
at fixed inclination (Vallado, *Fundamentals of Astrodynamics and Applications*, fourth edition,
§9.6). The calibrated coefficients use the generator's mean-radius convention.

The positive loss rate in SI units is B ρ √(μa) (1 − ω a cos i / v)², with B = Cd A / mass.
The common density table samples NRLMSISE-00 at 16 phases on the first release plane advanced
at class node rate, every day and 20 km, interpolating log density in time and altitude. This
approximation is intended for a cluster, with small differential node drifts. Numerical verification
uses the actual positions, uniform Earth rotation and the same weather, with DOP853 (180 s cap),
degree-two zonal gravity and continuous drag. Mode changes restart integration. The propagator
handles RTN impulse boundaries and mass changes. The two paths share no trajectory samples.

### Propulsive and nodal drift

Each height gives an outbound Hohmann half ellipse, a coast and a return half ellipse. Zero legs
vanish. Vis-viva sets impulse magnitudes. Each transfer takes half a nodal period at its semimajor
axis and accumulates relative phase and node. The planner neglects drag on the transfers.
Coasts integrate decay at midpoint steps up to three hours and resize the return leg. Falling
altitude advances phase. Each monotone portion of the relative phase curve is searched for all
integer wraps, with linear interpolation between samples. The absolute target moves on the
drag-free class orbit until that craft's arrival. The same solve handles different target planes
by requiring simultaneous node agreement within `node_tolerance_deg` (default 0.2°).
Small altitude changes in the two-body long-coast limit give Δv T ≈ 2 a |Δu| / 3 with Δu in radians.
This scaling omits transfer time. Burn execution at different latitudes and accumulated decay can
produce measurable misses, particularly over long coasts.

Hungarian assignment minimizes total Δv. Threshold perfect matching minimizes the maximum time. A second Hungarian solve at that
minimum makespan breaks ties by total Δv.
Optimality holds for the declared candidate grid and separable constraints. A sampled separation
failure does not trigger a search for a different assignment.

### Differential drag

The target is relative spacing, with a free common phase and a decaying final altitude. One
movable high-drag pulse lies inside low drag. The fleet reference uses the mean of each craft's
low B plus `fraction` (default 0.5) of its available increase. Along that decaying reference the
solver integrates loss per unit B and its first moment about arrival in steps up to three hours.
Equal final radius fixes each pulse's width in cumulative loss coordinates. Shifting it earlier
increases the final phase. Inverting the prefix integrals and bisecting the pulse start sets that
phase. The rates are linearized at the time-mean reference radius. The midpoint of the minimum
covering slot arc aligns with the fleet's mean reachable midpoint. An explicit `phase_offset_deg`
instead shifts the slots relative to the advancing reference phase. The earliest declared horizon
with a perfect matching bounds the search. By default the solver bisects from the preceding
infeasible deadline (or zero) to that horizon until the bracket is at most `refine_s` (3600 s).
An improved feasible result appears as a separate `refined` trade row. Dispersions and altitude
limits can make feasibility nonmonotone, so this is the earliest horizon found in the bracket.
Set `refine_s` to zero for fixed horizons. The ten-day example does this to leave recovery time.
Its 6° spread uses about 26% of the 23.06° predicted reachable span.

For identical cophasal craft under constant forcing, let ε be the difference in angular acceleration
between modes. Each craft spends H seconds in high drag to reach the same terminal rate. Sliding
its pulse from last to first spans ε H (T − H), maximized at H = T/2. The extreme pair starts and
ends with zero relative speed. With acceleration bounded by ε, the triangular speed envelope has
area ε T²/4. The windows attain that bound and fill every intermediate phase in this idealization.
See [Leonard, Hollister and Bergmann (1989)](https://doi.org/10.2514/3.20374) and
[Foster et al., Appendix B](https://arxiv.org/pdf/1806.01218). Time-varying density, dispersion and
discrete deadlines limit the optimality claim.

Optional `replan_epochs_s` trigger additional replays. At each epoch before arrival, the model
scales forecast loss by measured versus predicted fleet loss since the previous estimate and
recenters the windows, preserving assignment and arrival time. Mean states are assumed perfectly
known. The history gives the commands actually flown. Insufficient authority stops that variant.
All craft return to low drag after arrival without a hold controller.

## Reproduction and measured cost

From the repository root run the following commands, one at a time.

```sh
tools/test --jobs 1 --only-changed orbital_deployment
tools/test --jobs 1 --only-changed orbital_deployment -- --include integration
packages/orbital_astro/native/msis/build
(cd packages/orbital_deployment && mix run dev/bench.exs)
```

The build is optional. The benchmark loads the library if installed. On an M1 Pro with Erlang 29
and Elixir 1.20, warm medians of five trials in milliseconds with native MSIS were as follows.
The ten-day case uses 450 km, 53°, slots from 1° to 7°, initial phase steps of 0.001°, and four
drift heights for propulsion. The timings exclude input calibration, report assembly and replay.
Each column has its own median. Assignment includes construction of the selected windows.

| Strategy | Craft | Density | Candidates | Assignment | Total |
|---|---:|---:|---:|---:|---:|
| Drag | 12 | 7.26 | 0.07 | 0.11 | 7.43 |
| Drag | 48 | 7.18 | 0.33 | 0.47 | 7.97 |
| Drag | 200 | 7.19 | 5.59 | 3.09 | 15.71 |
| Propulsive | 12 | 7.27 | 3.69 | 0.06 | 10.96 |
| Propulsive | 48 | 7.23 | 18.73 | 3.61 | 29.86 |
| Propulsive | 200 | 7.26 | 177.18 | 283.63 | 468.02 |

One spacecraft-day with final mean estimation took 217 ms in Elixir and 29 ms with native MSIS.
The four-craft study above took 5.51 s end to end with native MSIS. Errors below are the largest
absolute spacing error relative to the first vehicle. Loss is the mean over the fleet.

| Actual band | Open-loop error | Loss | Replanned error | Loss |
|---|---:|---:|---:|---:|
| Low | 5.335° | 0.483 km | Insufficient authority | — |
| Moderate | 0.138° | 4.581 km | 0.040° | 3.757 km |
| High | 20.343° | 19.794 km | 0.136° | 15.416 km |

The moderate open-loop terminal radius differences from the first vehicle were below 44 m.
These numbers apply to the example geometry and epoch. An uncorrected schedule can be highly
sensitive to density, and replanning can run out of time to recover.
