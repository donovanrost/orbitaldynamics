# orbital_bench

Namespace `Orbital.Bench`.

Dev/test-only package: constellation assessment, maintenance-work and service-workload benchmarks, propagation and study benchmarks with their mix tasks, and the cross-check tests that run the reference mission's plans through the independent plan checker and exercise contact command delivery with the reference mission. It may depend on any package.

## Main modules

- `Orbital.Bench.Benchmark`, `Orbital.Bench.OperationalScale`
- `Orbital.Bench.ConstellationAssessment`, `MaintenanceWorkBenchmark`, `ServiceWorkload`
- `mix orbital.bench.propagation`, `mix orbital.bench.study` (and their `.report` tasks)

See the [distributed attitude trial](dev/attitude_trial.md) for local, loopback and Linux bridge reproduction.

See the [recorded observation](dev/observation.md) for offline replay, ground checks and worker comparisons. The [wheel sensing study](dev/wheel_sensing.md) compares passive fault indications on the same replay path.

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

On an Apple M1 with OTP 29 and Elixir 1.20.4, three 10,000-message batches of the 195-line Blue Book KVN example took 292–304 µs/message (median 299 µs, 1.53 µs/line, 1,364 heap words). The XML example took 537–634 µs/message (median 547 µs, 1,262 words). The XML result met the 1 ms target. KVN exceeded its 100 µs target. The initial KVN implementation took 567 µs/message. Profiling led to ASCII-specific padding removal. After optimization, right trimming took about 20% of traced time, field assembly 11%, binary splitting 9% and byte indexing 8%.

On the same host, the existing 10,000-state OEM decode benchmark (median of three) measured 2.32 µs/row before and 2.34 after for KVN, and 40.55 then 42.01 for XML. A single before/after run with 10,000 mixed TDM observations measured 2.17 then 2.31 µs/observation for KVN and 8.30 then 7.14 for XML. These TDM timings are descriptive single runs.

Run `mix run dev/antenna.exs` here to measure median gain lookup over five runs of 100,000 precomputed directions. On Apple M1, OTP 29 and Elixir 1.20.4, cosine and Gaussian gains took 0.044 and 0.085 µs/sample. A prepared axisymmetric cut took 0.120 µs and a full 5° grid took 0.244 µs, compared with 0.158 and 0.347 µs using coordinate-keyed maps. A mounted grid lookup with projected polarization axes took 1.021 µs, compared with 1.797 µs for the same calculation using quaternion rotations and a coordinate-keyed map.
