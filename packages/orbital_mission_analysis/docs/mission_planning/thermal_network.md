# Coupled thermal networks

Use `thermal_network` when distinct components can reach different limits.
In the [planning example](../../../orbital_mission_reference/priv/studies/thermal_network_planning.json),
the payload exceeds its operating range during service even though a
[lumped model](thermal_resource.md) accepts the activity. The full registry
name is `mission_analysis.resource.thermal_network`.

## Declaring a network

The configuration contains these lists. Supply empty lists for unused elements.

- `nodes` contains 1–32 isothermal bodies. Give each a unique `id`,
  `initial_temperature_k`, positive `heat_capacity_j_k`, and inclusive
  `survival` and `operating` ranges in K, each ordered from low to high.
  Operating limits must lie within survival limits. An optional `sink` gives
  `conductance_w_k` and `temperature_k`.
- Each entry in `couplings` joins two distinct nodes (`from`, `to`) once.
  Supply both `conductance_w_k` (G) and `exchange_area_m2` (R), using zero
  to disable a term. Heat from i to j is G(Tᵢ − Tⱼ) + σR(Tᵢ⁴ − Tⱼ⁴) W.
  R already includes area, view factor and effective emissivity. The same
  flux enters and leaves the two bodies with opposite signs.
- Up to 32 `surfaces` each name a `node`, `area_m2`, `absorptivity`,
  `emissivity` and either `normal_body` or the linked panel's `array` and
  `side` as in [solar heating](thermal_resource.md#linked-panel-surfaces).
  Optional `exposed_fraction` scales the entire area for every term.
- Up to 16 `heaters` each specify `id`, `node`, `power_w`, `on_k`,
  `off_k`, `initially_on` and optionally `enabled_modes`.

Declare `phase_heat_w` as a map from each used motion phase to watts by node.
Every mode supplies three parameters, for example

```json
{
  "network_heat_w": {"payload": 18},
  "network_rejection_w_k": {"bus": 0.5},
  "network_operating": ["payload"]
}
```

Unlisted nodes in each map contribute zero. Phase and mode heat add.
Extra rejection increases conductance to the node's declared sink.
Survival checks always apply. Operating checks apply to the listed nodes.
Missing phase or mode inputs leave the interval unknown.

A [component design](../../../orbital_components/priv/examples/network_design.json)
and its [conditions](../../../orbital_components/priv/examples/network_conditions.json)
illustrate installed instances. The binding supplies measured or declared
capacity and the four limits. Mass alone cannot determine heat capacity.
The design specifies connections, heaters and surfaces.

## Power and state

With heaters, set `battery_resource_id` to one battery on the same asset.
Only one heated network can claim it. At the start of every positive-duration
resource interval, T ≤ on_k sets the latch and T ≥ off_k clears it. Require
on_k < off_k. Inside the deadband the previous latch persists. A disabled
mode inhibits power and preserves the latch. Zero-duration samples never
switch the heater. The selected power is held for the entire interval,
including all internal solver steps. It heats the node and adds exactly the
same watts to the battery bus load. Declare other dissipation explicitly.

The pair shares one replay row, checkpoint and validity decision. Its
assumptions identify the battery and its state includes the electrical
balance. Battery-only shortcuts cannot establish support for the pair.
For a separate heat provider, `ThermalNetwork.exchange(state, "pack", provider)`
calls the unary function with the interval-start temperature in K and returns
a node map of signed watts for the caller to add to the heat input.
The [equivalent-circuit battery](battery_equivalent_circuit.md) uses
`battery_node` and `battery_resource_id` to exchange cell heat and read the
initial node temperature each interval, with or without heaters.

Check `resolution_status` over several resource grids. A synthetic 5400 s
cycle with 3600 s sunlight and 1800 s eclipse starts four 1000 J/K nodes
at 279 K. A 12 W heater switches at 280 and 285 K on an ideal 30 Wh store.
The table compares against independently integrated RK4 with the same
controller sampling. The last column sums absolute interval differences
in rejected energy and divides by total heat input plus absolute rejection.

| Interval | Heater duty | Final charge | Max node error (K) | Relative loss error |
|---|---:|---:|---:|---:|
| 60 s | 10.000% | 94.000% | 3.59e-5 | 1.35e-7 |
| 20 s | 10.000% | 94.000% | 3.98e-6 | 1.50e-8 |
| 5 s | 9.722% | 94.167% | 2.49e-7 | 9.35e-10 |

The finer controller switched off 15 s earlier. Tightening solver tolerance
alone cannot resolve a change in heater duty.

## Environment and fidelity

With surfaces, supply `environment` with `irradiance_w_m2` (S), `albedo` (a),
`olr_w_m2` (L), `space_temperature_k` (Tₛ), `shadow_model` and `event_search`.
[Shared solar geometry](solar_generation.md) supplies the midpoint Sun ray
and visible fraction f, including finite-Sun penumbra when configured.
Use `solar_radius_km` and a range provider or `solar_distance_km` in that case.

For exposed area A, normal n, Sun direction s, Earth view F and sub-satellite
solar zenith angle z, the absorbed and rejected powers in W are

```text
direct    = α A S max(0, n·s) f
albedo    = α A a S F max(0, cos z)
Earth IR  = ε A F L
rejection = ε σ A [T⁴ − (1 − F) Tₛ⁴]
```

Emission toward Earth still removes heat. The spherical Earth view follows
from integrating projected solid angle over the visible portion of the
Earth disc. Set k = Earth radius / geocentric distance, u = n·nadir,
c = √(1−k²) and v = √(1−u²). F is k²u for u ≥ k, zero for u ≤ −k, and
otherwise equals

```text
[acos(c/v) − c sqrt(k²−u²) + k² u acos(−cu/(kv))] / π
```

See [Cunningham on Earth radiation](https://ntrs.nasa.gov/citations/19630003072)
for geometric background and [NASA's thermal balance overview](https://www.nasa.gov/smallsat-institute/sst-soa/thermal-control/).
Choose albedo and outgoing longwave radiation together for the orbit and
thermal time scale using [Anderson, Justus and Batts](https://ntrs.nasa.gov/citations/20020004360).
The cosine approximation can miss a partly illuminated cap near the
terminator and at high solar beta angles. There are no spatial maps,
self-shadowing, specular paths, internal gradients or variable properties.

## Integration and interpretation

Set `absolute_tolerance_k` (1e-12 to 1 K) and `max_substeps_per_interval`
(1–4096). A linear singleton uses the exact lumped evolution. Otherwise
[Alexander's L-stable SDIRK2](https://doi.org/10.1137/0714068) uses
γ = 1 − 1/√2, simplified Newton iteration and shared LU factors.
Step doubling estimates local error from the maximum temperature
difference divided by three. Invalid stages, failed convergence or excess
error cause subdivision. Exhausting the budget gives an unknown result.
Flux integrals use the accepted stage weights.

Under constant forcing the weighted speed Σ Cⱼ |T′ⱼ| cannot increase.
The heat-rate Jacobian has nonnegative off-diagonals and nonpositive
column sums. Thus node i can move at most Δt Σ Cⱼ |T′ⱼ(0)| / Cᵢ.
If a limit is reachable, cubic Hermite interpolation searches stationary
points and crossings, including excursions with safe interval endpoints.
Otherwise the reported extrema use accepted step endpoints.

**Interior extrema and crossings are numerical estimates and are not certified.**
Step doubling controls the local endpoint error estimate. Cubic Hermite
interpolation has no separate error control. A numerical endpoint outside
a limit always triggers the crossing search, even beyond the predicted reach.
Inspect `thermal_history` for each node's extrema and each limit's
`margin_k`, `method` (`endpoints` or `resolved`), `first_crossing_s` and
`outside_s`. The smallest applicable margin identifies the limiting node.
Replay handoffs use `thermal_network_state` keyed by model id, with exact
`temperature_k` and `heaters` key sets. Quality bounds use `model_id/node_id`.
Linked drives require full replay state and cannot use this reduced handoff.

The regression fixtures give the following absolute errors. Zero means the
computed difference rounded to zero in floating-point arithmetic.

| Comparison | Observed | Acceptance |
|---|---:|---:|
| Two-node conduction versus the decaying difference mode | 3.16e-5 K | 0.01 K |
| Linear heat balance over 4000 J | 0 J | 1e-9 × throughput + 1e-9 J |
| 300 K radiator equilibrium from 260 and 350 K | 0 K | 1e-6 K |
| Earth view versus projected ring quadrature | 7.44e-15 | 1e-9 |
| Sinusoidal gain and lag versus sampled response | 4.26e-14 and 1.71e-14 rad | 1e-9 each |
| Gain and lag versus continuous response | 6.31e-6 and 0.00874 rad | ωΔt = 0.01745 |

The sinusoid uses a 100 s time constant and 360 samples per cycle.
Its continuous gain is 1/√(1+(ωτ)²) and its lag is atan(ωτ).
The independent checker compares small fixed-surface networks (up to eight
nodes and one day) with Richardson-extrapolated RK4 to 0.01 K. The orbit
test allows relative loss error up to 1e-3.

## Batch replay

Mix builds the shared battery and thermal adapter. Ordinary compact and detailed replay
can precompute 2–128 positive intervals of one segment with known mode and
phase, multiple nodes and no thermal surfaces, linked drives, electrical
strings or direct bus coupling in the paired solve.
For known declared bus generation, the [combined step](../../../../docs/rust.md#combined-resource-replay)
adds heater watts to mode load and advances an energy store or converter pack.
With a battery node the pack reads the starting temperature and returns signed
heat in that interval. Without cell feedback an independent thermal batch
can still supply heater load to a scalar electrical callback. OTP samples
spacecraft state and pointing, charges two evaluations per paired row and
builds each report in the original order. A failed input discards the unused suffix.
The checkpoint contains only consumed rows.

Individual calls, zero duration, singleton chunks, nonrepresentable time
differences, active planning work budgets, insufficient admission or evaluation
headroom and the first uncomputed row use the scalar path. Analytic networks
retain integer-valued extrema and ties in Elixir. Surface callbacks, linked
drives, electrical strings and callback-dependent cell feedback remain scalar unless
covered by the optional platform. The independent verification model is
unchanged. Fleet workers may precompute because wallet and atomic counters
still charge one callback at a time. A lease rejection discards any unused
suffix. Active planning work scopes keep the scalar path to avoid speculative
solves against a hard global callback cap and to provide the scalar reference
for parity checks. See the [host API and measurements](../../../../docs/rust.md#thermal-network-replay).

Rebuild `packages/orbital_mission_analysis/native/platform/build` from the
repository root and load platform ABI 11 on every worker. The native batch
handles fixed surfaces, supported holds and motion, and dense searches.
It returns new violations to scalar replay for complete evidence, then
can resume on the original grid. Linked drives and the analytic singleton
use scalar replay. The fleet benchmark accepts `--thermal single` or `--thermal network`.
Use `--wheels battery` for a matched 60 s resource cadence on all arms.

## Scheduling cost and refusal evidence

In compact fleet proposals with route screens enabled, the first booking
on an empty spacecraft timeline gets a full resource assessment after
timing, the arc probe, tracking and successor fit. A network requests this
order for the complete model set, including any linked battery. A violation
refuses the attempt before sampled paths, even if the path would also fail.
The attempt then has resource evidence and no sampled path results.
An unknown resource result still requires path checks, and a path failure
takes priority over that unknown. Only supported or disabled resources and
successful path checks allow a booking.

This check uses the candidate's actual motion, service and return timeline.
A violation in idle replay alone cannot rule out service. With existing
bookings, the network leaves paths first. A linked circuit battery can
request early assessment for appends when peak load exceeds initial
discharge capability at the pack node's starting temperature. The pair
then runs together. Insertions always check paths first. Final verification is unchanged.
Evaluation budgets charge the work performed, so a tight budget can be
exhausted at a different point. See the [fleet measurements](refined_fleet_scaling.md#circuit-battery-screening).
