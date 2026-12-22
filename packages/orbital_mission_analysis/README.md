# orbital_mission_analysis

Namespace `Orbital.MissionAnalysis`.

The generic, mission-independent mission-analysis engine: runner, assets, requests, the model and path-check behaviours, opportunity search, attitude/path/resource checks, scheduling (including command delivery) and the screening behaviours that reference adapters implement. It names no payload model, reference mission, study or validator.

## Main modules

- `Orbital.MissionAnalysis`, `Asset`, `Request`, `Evaluation`
- `Orbital.MissionAnalysis.Model`, `Path.Check`, `PairScreen`, `Screening` behaviours
- `Orbital.MissionAnalysis.Scheduling` (and `Scheduling.CommandDelivery`)
- `Orbital.MissionAnalysis.Motion`, `Budget`, `ReportData`

## Workspace dependencies

`orbital_artifact`, `orbital_data_storage`, `orbital_events`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

`Models.Registry` reads `:mission_models` and `:mission_path_checks` from loaded applications. See [reference missions](docs/mission_planning/reference_missions.md#adding-a-payload) for discovery and mode binding.

Built on it: `orbital_imager` and `orbital_reflector` (payload plugins), `orbital_mission_reference` (reference app), `orbital_mission_verification` (independent checker), `orbital_bench`. Design notes are in `docs/mission_planning/`.

## Tests

```sh
tools/gate orbital_mission_analysis
cd packages/orbital_mission_analysis && mix test
```
