# Voltage-limited battery planning

Use the battery resource with `storage` set to `equivalent_circuit` to check
whether a balanced pack can supply the requested power at the current state of
charge (SOC) and temperature. Omit `storage` for the [energy balance with
optional continuous ratings](solar_generation.md#power-conditioning-and-storage-limits).
Both use the same loads, activity timeline and generation providers.

## A runnable comparison

From `packages/orbital_mission_reference`, start `iex -S mix` and run the
following example. It uses the synthetic [cell record](../../../orbital_components/priv/examples/circuit_cell.json).
The pack has seven cells in series in each of four parallel strings.

```elixir
alias Orbital.MissionReference.{ReferenceMission, Design.Cell, Attitude.Reference}
load = fn name -> ReferenceMission.load!("priv/studies/" <> name <> ".json") end
mission = load.("reference_energy")
base = put_in(load.("illumination_solar"), ["resources", "sample_steps_s"], [2])
path = ["resources", "assets", "demo-1", Access.at(0), "configuration"]
record = File.read!("../orbital_components/priv/examples/circuit_cell.json") |> :json.decode()
design = %{"series" => 7, "parallel" => 4, "charge_converter_efficiency" => 0.9,
           "discharge_converter_efficiency" => 0.9}
study = get_in(base, path) |> Map.take(~w(phase_load_w generation))
        |> Map.merge(%{"initial_soc" => 0.6, "temperature_k" => 298,
                       "max_depth_of_discharge" => 0.84})
usage = %{"calendar_days" => 1825, "calendar_k" => 298, "mean_soc" => 0.8,
          "throughput_ah" => 12000, "cycle_k" => 298, "depth" => 0.8}
for inputs <- [study, Map.put(study, "temperature_k", 263), Map.put(study, "usage", usage)] do
  config = Cell.configuration!(record, design, inputs)
  Reference.run!(mission, put_in(base, path, config))["activities"] |> length()
end
```

The counts are `[1, 0, 0]`. The 500 W reflecting mode tests instantaneous
supply. The [regression](../../../orbital_bench/test/orbital/bench/plan_validation/circuit_test.exs)
integrates the same pack's reference OCV curve to convert SOC into Wh.
Full capacity is 312.9 Wh, 60% SOC gives 179.4492 Wh and the 16% reserve
gives 44.37216 Wh. With both converter efficiencies at 90% and unit cell
efficiencies, the energy model books one activity. It cannot see the cold
voltage limit. The warm circuit also books that activity, with about
20.7 W discharge headroom. At 263 K it declines. The warm aged pack
also declines with 79.4% remaining capacity and 1.477 times the original
resistance. These synthetic factors illustrate sensitivity to usage.

## Cell data and conventions

The installation and study above supply the battery fields outside `cell`.
Optional `initial_polarization_v` defaults to zero for a rested cell. The
[assembler](../../../orbital_mission_reference/lib/orbital/mission_reference/design/cell.ex)
reads the cell record directly. It checks units, SOC axes and temperature
conditions across facts. The ordinary scalar components resolver continues
to select quantity facts. Keep the source revision with the study when
using your own data.

The direct `cell` map has these inputs.

| Fields | Meaning |
| --- | --- |
| `capacity_ah`, `reference_k` | Fresh cell Ah and OCV reference temperature |
| `soc`, `temperature_k` | Strictly increasing axes with 2–128 entries each. SOC spans 0 through 1 |
| `ocv_v`, `entropy_v_k` | Open-circuit voltage and its temperature derivative at each SOC |
| `charge_ohm`, `discharge_ohm` | Positive series resistance matrices, one row per K knot and one column per SOC knot |
| `min_v`, `max_v`, `charge_a`, `discharge_a` | Cell voltage limits and continuous current magnitudes |
| `charge_window_k`, `discharge_window_k` | Inclusive lower and upper temperatures in the characterized domain |
| Optional `rc` | Fixed `capacitance_f` and a `resistance_ohm` vector over temperature |
| Optional `ageing` | Dose scales and four sets of loss or growth parameters |

The example represents an invented 3 Ah layered-oxide/graphite cell. It uses
hand-selected OCV and entropy knots, linear interpolation between them and a
pulse resistance of 0.040 Ω on discharge or 0.045 Ω on charge multiplied by
1 + 2(z − 0.5)² at each SOC knot z. At 250, 263, 298, 330 and 360 K the
multipliers are 5, 3, 1, 0.8 and 0.75. The same multipliers apply to the
0.020 Ω polarization resistor. The 1500 F capacitor gives a 30 s reference
time constant. All curves, limits and ageing coefficients are synthetic.
The recorded test protocols describe the intended interpretation of each
fact. No hardware measurements are claimed.

## Electrical step

Use the [Thévenin convention](https://thevenin.readthedocs.io/stable/user_guide/model_description.html)
with positive cell current i on discharge. For cell capacity Q in Ah,
polarization voltage v₁ and time in seconds,

```text
U = Uref(z) + (T − Tref) dU/dT(z)
x = U − v₁                 V = x − i R₀
dz/dt = −i / (3600 Q)      dv₁/dt = (i − v₁/R₁) / C₁
```

The temperature is fixed for the resource interval. The solver interpolates
R₀ bilinearly and R₁ linearly. Outside the temperature grid the outcome is
unknown. Inside it a temperature outside the charge window inhibits charging,
and one outside the discharge window violates a positive demand.
Coulombic efficiency is one. The following power conversion applies to regulated
source configurations. For direct transfer see [direct battery bus](#direct-battery-bus).
Converter losses apply only between bus and pack.
Divide a bus deficit by discharge efficiency or multiply a negative surplus
by charge efficiency, then divide by the number of cells to obtain signed P.

The low-current root is 2P / (x + √(x² − 4R₀P)). Before evaluating that root,
limit discharge to the least of the current rating, x/(2R₀) and
(x − Vmin)/R₀, floored at zero. A shortfall records unserved bus Wh and
the first capability crossing offset in seconds. On charge, the signed
current cannot fall below −Imax or (x − Vmax)/R₀. Full cells curtail
surplus. The same cutoff reduces usable charge at high rate or low
temperature without an additional capacity correction.

The resource samples generation at the midpoint. The integrator predicts
current at the start of each piece, then corrects it at predicted midpoint
SOC and the exponential mean polarization. With current held constant,
v₁ approaches iR₁ exponentially. During constant-voltage charge,
R₀i + v₁ = U − Vmax. On each linear OCV segment the solver integrates
the two exponential modes of current and polarization exactly for frozen
R₀ (one mode without RC). It predicts midpoint SOC from the integrated
charge, then repeats the solve with R₀ at that midpoint. Resistor heat is
the integral of i(U − Vmax) less the change in capacitor energy.
During discharge at cutoff with RC the step is at most 0.1 C₁R₁R₀/(R₁ + R₀).
A held-current estimate locates SOC knots and endpoints. The solver keeps
one bracket per transition and refines it to a billionth of the proposed
piece duration, bounded between 0.1 ns and 10 µs. Exceeding 4096 pieces yields unknown. These sampled checks have no
certified interior bound. Compare several resource cadences.

State includes `soc`, signed cell `polarization_v`, absolute pack
`throughput_ah`, cumulative `heat_j` and bus `unserved_wh` and `curtailed_wh`.
Each positive interval reports endpoint pack `terminal_v` and `current_a`,
temperature, interval heat and substep counts. The reserve margin is the SOC
fraction above 1 − maximum depth of discharge. Wh-only execution ledgers
cannot represent polarization and reject circuit handoffs.

## Direct battery bus

With [battery-bus channels](solar_generation.md#unregulated-battery-bus), the
pack terminal sets the array voltage. The load draws constant power P.
For series count Ns, parallel count Np and discharge-positive cell current i,
solve the following balance at each predicted state.

```text
Vbus = Ns (U − v₁ − i R₀)
H(i) = Vbus (Σ Iarray(Vbus) + Np i) − P
```

Current ratings, SOC endpoints, directional temperature windows and the
cell voltage limits bound i. The solver splits at zero for the two resistance
tables and at each bypass knee and string cutoff. Within one piece the
array current I is decreasing and concave. Hence
H″ = Vbus′² (2 I′ + Vbus I″) + 2 Np Vbus′ is negative. Starting at the
highest voltage, take the first rising zero, including a marginal maximum.
This deterministic quasi-static rule makes no claim about controller
stability. The isolated pack peak x/(2R₀) need not maximize combined power.
At or above the charge ceiling, charge is blocked. At or below cutoff,
discharge is blocked. Neither limit forces current in the opposite direction.
For example, a cooling full pack can have open voltage above the ceiling.
The shunt diverts surplus array power while the terminal follows that open
voltage. A nonpositive open terminal yields unknown. Full traces flag
`discharge_temperature_blocked` outside the discharge window.

At the charge clamp a surplus H flows to the shunt. Constant-voltage
pieces use the mean taper current at fixed voltage. Other shunting pieces
use midpoint power. Free operation contributes zero shunt energy. Illumination
is frozen at the resource midpoint. Changes of regime, direction, SOC knot
or shed set cause piece subdivision. Reserve includes interior piece endpoints.
Identical forcing and carried state give equal joined voltages. Load,
illumination or temperature changes can produce physical or sampled jumps.

To shed the payload before an auxiliary load, use
`"shed_order": ["payload", "aux"]` on the battery and
`"power_load_w": 100, "sheddable_w": {"payload": 40, "aux": 15}`
in a mode. The two groups are part of the 100 W. Phase and heater demand
stay essential. If there is no root, drop whole groups in order until a
solution exists. They stay off until the next timeline segment, including
across grid edges and replay checkpoints. Any shed energy violates
`battery_bus_load_shed`, so a booking cannot rely on an unpowered payload.
For remaining essential shortfall, use the global maximum of H, breaking
ties at higher voltage, and accumulate the deficit in `unserved_wh`.

Full samples give `bus_start_v`, endpoint `terminal_v`, pack `current_a`,
endpoint `bus_mode` and channel currents, mean `generation_w` and `shunted_w`,
`shed_groups`, `shed_wh` and `shed_by_group_wh`. Compact state retains cumulative
shed Wh by group and in total, shunt Wh in `curtailed_wh`, and voltage extrema
and the latch under `bus`. The fixed-panel native batch uses the same law.
Articulation and linked temperatures use scalar replay. Energy certificates
and the independent regulated plan checker decline the direct bus.
No resistive loads, discrete shunt sections, controller dynamics, bus harness
loss or thermal deposition of shunted energy are modeled.

### Coupled integration error

The [independent comparison](../../test/orbital/mission_analysis/resource/electrical_test.exs)
uses a 30 W load for 300 s, the eight-cell pack in the reserve example with
a 0.05 Ω, 600 F polarization branch, and zero array series and blocking drops.
At every RK4 stage it bisects the terminal equation with an explicit diode
current. Halving the reference step from 0.25 to 0.125 s changes both states
by less than 1e−12. The last column inserts a boundary one third of the way
through every resource step. The errors approach second order for this smooth case.

| Step (s) | Absolute SOC error | Absolute polarization error (V) | SOC change with inserted boundaries |
| ---: | ---: | ---: | ---: |
| 60 | 2.450e−6 | 2.425e−5 | 1.623e−6 |
| 10 | 9.209e−8 | 7.266e−7 | 6.105e−8 |
| 2 | 3.911e−9 | 2.923e−8 | 2.604e−9 |
| 0.5 | 2.473e−10 | 1.828e−9 | 1.648e−10 |

## Thermal exchange and ageing

For [explicit network coupling](thermal_network.md), omit the battery's
top-level `temperature_k` and set the network's `battery_resource_id` and
`battery_node` to the battery and node identifiers. Heaters are optional.
The network reads the initial node temperature, latches heaters, adds their
load to the bus and advances the cells. It then integrates with heater watts
and interval-average pack heat before committing both states. The next
interval sees the updated temperature. No implicit feedback occurs.

Cell heat rate is i²R₀ + v₁²/R₁ − iT dU/dT. The resistor integral includes
relaxation at rest. Capacitor energy is ½C₁v₁². Reversible heat can cool
the node. See [Bernardi, Pawlikowski and Newman](https://doi.org/10.1149/1.2113792)
for the energy balance. Converter dissipation belongs outside the cell.
Constant-current tests close electrical work plus resistor heat and capacitor
energy. The corrected constant-power step approximates current and has
integration error.

`Orbital.MissionAnalysis.Resource.Battery.Ageing.factors/2` takes the cell's
`ageing` and the study's `usage`. It computes separate calendar and cycle
terms for relative capacity loss and resistance growth. Each term is

```text
coefficient × exp(activation_k × (1/reference_k − 1/T))
            × (dose/reference_dose)^exponent × stress^stress_exponent
```

Calendar dose is days at mean SOC. Cycle dose is absolute Ah per cell in
both directions at the declared depth. Stress is the respective SOC or depth
fraction. The two losses subtract from unity and the two growth terms add
to unity. Both resistances scale together. The formula uses empirical
[time and temperature dependence](https://publikationen.bibliothek.kit.edu/1000133836/117458694)
with illustrative coefficients. Age is fixed throughout replay. No automatic
cycle counting, cell imbalance, hysteresis or electrochemical degradation
mechanism is modeled.

## Checks and replay cost

The [independent checker](../../../orbital_mission_verification/lib/orbital/mission_verification/plan_validation/circuit.ex)
uses RK4 with step doubling and Richardson extrapolation. It checks supported
standalone traces up to one day with fixed temperature, declared generation
or saved fixed-panel observations. It limits each cadence to 500,000 coarse
steps including sample overhead. Other cases report unsupported.

The [orbit regression](../../../orbital_bench/test/orbital/bench/plan_validation/circuit_test.exs)
charges one 3 Ah cell at 3 W for 3600 s and discharges at 6 W for 1800 s.
Initial SOC is 0.6. The errors below are absolute final differences from
independent integration on this smooth fixture.

| Step (s) | SOC | Polarization (V) |
| ---: | ---: | ---: |
| 60 | 4.38e-6 | 2.76e-5 |
| 10 | 1.74e-7 | 8.28e-7 |
| 2 | 7.47e-9 | 3.33e-8 |
| 0.5 | 4.73e-10 | 2.09e-9 |

Energy screens, phase transfers and idle or articulated reserve certificates
decline for circuit storage. Exact prefixes retain all cell state. The
[fleet screening order](refined_fleet_scaling.md#circuit-battery-screening)
uses the initial discharge capability to decide whether to replay before
sampled paths on empty timelines and appends. This applies to standalone
and thermally linked packs. A path failure still takes priority over an
unknown resource result. Rebuild
`packages/orbital_mission_analysis/native/platform/build` and load ABI 11 on
each worker for compact finite-Sun batches with body-fixed panels on fixed
or moving attitudes. Articulated circuit replay stays scalar. A circuit
reserve violation returns the suffix to scalar replay, even during an
already recorded reserve excursion in a paired thermal network. The fleet
benchmark accepts `--circuit --wheels battery` for a 60 s cadence and
`--thermal network` for the paired case.

The default 7s4p benchmark pack has 312.9 Wh of reference energy. At 298 K
and full charge with no polarization it can supply 580.6 W at the bus.
Braking can retain the 500 W reflecting mode and add 200 W. Without enough
solar input, that peak exceeds the 6 A per-cell rating even though the
unrated 50 Wh control accepts it. Use `--circuit --circuit-parallel 6` for
a 469.35 Wh pack that carries this peak at the initial 70% SOC.
