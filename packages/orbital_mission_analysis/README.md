# orbital_mission_analysis

Namespace `Orbital.MissionAnalysis`.

The generic, mission-independent mission-analysis engine: runner, assets, requests, the model and path-check behaviours, opportunity search, attitude/path/resource checks, scheduling (including command delivery) and the screening behaviours that reference adapters implement. It names no payload model, reference mission, study or validator.

## Main modules

- `Orbital.MissionAnalysis`, `Asset`, `Request`, `Evaluation`
- `Orbital.MissionAnalysis.Model`, `Path.Check`, `PairScreen`, `Screening` behaviours
- `Orbital.MissionAnalysis.Scheduling` (and `Scheduling.CommandDelivery`)
- `Orbital.Attitude.Motion`, `Budget`, `ReportData`

## Native replay

Mix builds the [recorder timeline](../../docs/rust.md#mission-recorder-timeline)
binding separately with Rust 1.91 or later. Ship the same build and private
library to workers. The sampled runner retains the scalar step for initial
observations, small batches, compact contact-free replay, unknown or invalid
inputs, incompatible grids and unavailable bindings. Contact rates are net
bit/s after efficiency. Mandatory delivery owns the read port.

Mix builds the [fixed-panel solar batch](../../docs/rust.md#solar-generation)
for `Resource.Generation.SolarArray.evaluate_many/2` and certified phase
transfers. It needs Rust 1.91 and a host linker. The following platform
library remains optional and keeps its existing ABI.

Build `packages/orbital_mission_analysis/native/platform/build` from the
repository root with Rust 1.91 or later. On each planning VM call
`Orbital.MissionAnalysis.Native.load!/1` with the absolute path to
`native/platform/target/release/liborbital_platform` under this package,
without an extension. ABI 11 provides terrestrial trajectory sampling,
finite-Sun contacts, fixed-hold structural shadow checks, compact battery, wheel and [thermal network](docs/mission_planning/thermal_network.md) replay, articulated terminal hold bounds
and fixed-attitude limb checks. Rebuild the library before loading it on workers.
See [articulated solar arrays](docs/mission_planning/solar_generation.md#articulated-panels) for joint commands and native replay coverage.
The optional J2 batch propagator has its own loader.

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
