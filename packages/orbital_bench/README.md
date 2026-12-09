# orbital_bench

Namespace `Orbital.Bench`.

Dev/test-only package: constellation assessment, maintenance-work and service-workload benchmarks, propagation and study benchmarks with their mix tasks, and the cross-check tests that run the reference mission's plans through the independent plan checker and exercise contact command delivery with the reference mission. It may depend on any package.

## Main modules

- `Orbital.Bench.Benchmark`, `Orbital.Bench.OperationalScale`
- `Orbital.Bench.ConstellationAssessment`, `MaintenanceWorkBenchmark`, `ServiceWorkload`
- `mix orbital.bench.propagation`, `mix orbital.bench.study` (and their `.report` tasks)

## Workspace dependencies

may depend on any package (`dev_only: true, deps: :any` in `packages.exs`); today it uses `orbital_artifact`, `orbital_astro`, `orbital_campaign`, `orbital_contacts`, `orbital_foundation`, `orbital_mission_analysis`, `orbital_mission_reference`, `orbital_mission_verification`, `orbital_propagators_nx`, `orbital_reflector`, `orbital_replanning`, `orbital_studies`, `orbital_timeline`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Bench.ArtifactCatalog`, the contract modules this package owns.

Cross-package tests live here when they need packages that must not depend on each other, for example `test/orbital/bench/scheduling/command_delivery_test.exs` (contacts + mission reference + plan checker).

## Tests

```sh
tools/gate orbital_bench
cd packages/orbital_bench && mix test
```

Measure CCSDS KVN and XML throughput with `MIX_ENV=test mix run dev/ccsds.exs` in this package. The benchmark reports median per-row cost for 10,000 and 100,000 states, separately for format I/O, accepted planning imports, epoch conversion and comparison rows. Run `MIX_ENV=test mix run dev/ccsds.exs cdm` for a batch of 10,000 conjunction messages per format, reported in µs/message and decoded heap words.
