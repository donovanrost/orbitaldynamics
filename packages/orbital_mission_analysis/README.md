# orbital_mission_analysis

Namespace `Orbital.MissionAnalysis`.

The generic, mission-independent mission-analysis engine: runner, assets, requests, the model and path-check behaviours, opportunity search, attitude/path/resource checks, scheduling (including command delivery) and the screening behaviours that reference adapters implement. It names no payload model, reference mission, study or validator.

## Main modules

- `Orbital.MissionAnalysis`, `Asset`, `Request`, `Evaluation`
- `Orbital.MissionAnalysis.Model`, `Path.Check`, `PairScreen`, `Screening` behaviours
- `Orbital.MissionAnalysis.Scheduling` (and `Scheduling.CommandDelivery`)
- `Orbital.Attitude.Motion`, `Budget`, `ReportData`

## Declared battery power

Mix builds the [battery adapter](native/resource/src/battery.rs) for declared
constant and piecewise-constant bus watts. The runner retains midpoint
state and orientation callbacks, budget charging and evidence order. Initial
checks, small or unresolved batches, custom generation, solar feedback and
screening bounds stay scalar. Fixed-temperature regulated circuits and ideal
or rate-limited energy stores use the [shared steps and restart contract](../../docs/rust.md#regulated-battery-replay).
The same binding handles [paired heater and cell feedback](../../docs/rust.md#combined-resource-replay)
for declared inputs. Deploy the resource binding and matching modules together.
The optional platform uses the [host power loop](../../docs/rust.md#power-loop)
for fixed arrays with rated or regulated output and either store. It stops
before unsupported intervals for scalar evidence and accounts for structural
shade only on accepted steps. The [screened replay](../../docs/rust.md#screened-replay) couples rated generation
to surface heat, sampled heaters and storage. The [direct bus solver](../../docs/rust.md#direct-bus-replay)
couples array current and pack voltage in host Rust. NativeBattery retains
segment latch resets and routes the first refused interval to scalar replay.

## Native replay

Mix builds the [shared-demand scheduler](../../docs/rust.md#shared-site-demand)
for joint and asset proposals, capture trimming and accepted service debits.
The scheduling layer retains callbacks, resource reassignment, worker waves
and reports. Verified route, verified fleet and relay use distinct policies.

Mix builds the [recorder timeline](../../docs/rust.md#mission-recorder-timeline)
binding separately with Rust 1.91 or later. Ship the same build and private
library to workers. The sampled runner retains the scalar step for initial
observations, small batches, compact contact-free replay, unknown or invalid
inputs, incompatible grids and unavailable bindings. Contact rates are net
bit/s after efficiency. Mandatory delivery owns the read port.

Mix builds the [fixed-panel solar batch](../../docs/rust.md#solar-generation)
replay. Deploy the batch encoder and solar binding together. The encoder
supplies original harness and cell resistances for Rust preparation. The
separate platform binding consumes fixed-temperature strings already
conditioned by the ground model, including for direct battery coupling.
See [eligibility and scalar fallback](docs/mission_planning/thermal_network.md#batch-replay).

The [standalone UTC example](../../examples/platform_illumination_consumer/README.md)
exercises the host libraries independently of the optional binding. See the
[calculation contracts and rollback](../../docs/rust.md#reflector-and-stationary-holds).

Build `packages/orbital_mission_analysis/native/platform/build` from the
repository root with Rust 1.91 or later. On each planning VM call
`Orbital.MissionAnalysis.Native.load!/1` with the absolute path to
`native/platform/target/release/liborbital_platform` under this package,
without an extension. ABI 11 provides terrestrial trajectory sampling,
finite-Sun contacts, fixed-hold structural shadow checks, compact battery, wheel and [thermal network](docs/mission_planning/thermal_network.md) replay, articulated terminal hold bounds
and fixed-attitude limb checks. Rebuild the library before loading it on workers.
The [host replay](../../docs/rust.md#articulated-replay) returns accepted joints and battery state together.
See [articulated solar arrays](docs/mission_planning/solar_generation.md#articulated-panels) for joint commands and native replay coverage.
The optional J2 batch propagator has its own loader.

Platform replay uses [position queries](../../docs/rust.md#orbit-queries)
and separate Sun samples. The states batch retains the inertial position
and big-endian 128-byte ground report. It contains no spacecraft velocity.

A screening adapter can supply a covered `Orbital.Astro.Trajectory` through
`trajectory/5`. Unsupported contact searches and battery phases use scalar
callbacks. Explicit native limb checks require the library. See the
[attitude guide](docs/mission_planning/attitude_planning.md#batched-sampled-replay).

## Workspace dependencies

`orbital_artifact`, `orbital_data_storage`, `orbital_events`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

`Models.Registry` reads `:mission_models` and `:mission_path_checks` from loaded applications. See [reference missions](docs/mission_planning/reference_missions.md#adding-a-payload) for discovery and mode binding.

Built on it: `orbital_imager`, `orbital_reflector` and `orbital_transceiver` (payload plugins), `orbital_mission_reference` (reference app), `orbital_mission_verification` (independent checker), `orbital_bench`. Design notes are in `docs/mission_planning/`.

## Tests

```sh
tools/gate orbital_mission_analysis
cd packages/orbital_mission_analysis && mix test
```
