# Sampled planning for 6,000 spacecraft

From the orbital_dynamics package, run a reference mission with compact pair reports and four local discovery workers.

```sh
mix orbital.mission.run --manifest mission.json --output report.json --compact --discovery-workers 4
```

The reference loader accepts up to 6,000 spacecraft and 16 MB of JSON. For fleets above 100 assets, preparation checks the projected trajectory sample count times the number of requests (at least one) against three million before J2 propagation. Each request receives a global scheduling decision. Compact output keeps pair outcomes, counts and explanations, and omits dense sampled model diagnostics. The CLI writes top-level arrays incrementally. The planner still retains the result tree in RAM.

The default uses one worker and retains samples. To distribute sampled discovery, pass existing BEAM node names to the library, with matching application code on each node.

```elixir
ReferenceMission.run!(mission,
  include_samples: false,
  discovery_workers: 4,
  discovery_nodes: [node(), :"worker@compute-host"]
)
```

The worker count bounds total concurrent chunks across all nodes. Each chunk contains up to 16 assets. Workers evaluate opportunities independently and return repeated model evidence once per chunk. The coordinator preserves input order, applies availability and delivery constraints, and schedules the full fleet. Independent worker processes require process-independent model and environment callbacks. A worker error fails the run. Distributed propagation and Monte Carlo studies have a separate execution API.

Identical built-in imaging or illumination queries in the sampled campaign environment share discovery within each spacecraft. Request identities, values, costs and opportunities remain separate for scheduling. Custom models, custom providers, segmented requests and refined opportunity searches keep independent discovery. Refined, attitude, operations/replay, and workbench runs have separate constraints and have not been qualified at this size.

## Benchmark

```sh
/usr/bin/time -l env MIX_ENV=test mix run dev/benchmark_sampled_fleet.exs 6000 9 4
```

The benchmark uses 6,000 J2 spacecraft, a 250-second horizon, 20-second outputs, a 10-second maximum propagation step and nine illumination requests at three sites. Each group of three shares its physical search. The clock includes propagation, discovery, scheduling and report construction. Peak process RSS includes VM startup and excludes writing the full report in this harness.

| Configuration | Planning seconds | Peak process RSS, decimal MB |
| --- | ---: | ---: |
| Serial, before search reuse, with large-fleet admission enabled | 64.01 | 775 |
| Serial, with shared searches | 23.99 | 422 |
| Four workers, copying repeated report evidence | 11.26 | 1,863 |
| Four workers, sharing repeated report evidence within each chunk | 8.21 | 432 |

Each line is one local Apple M1 observation. All runs generated 1,155 opportunities and scheduled all nine requests. Different spatial distributions, independent demand, longer horizons and denser output change both the work and the amount of evidence. Time and memory for another workload require a separate measurement.

A separate CLI run loaded the same fleet from a 2.6 MB manifest and wrote compact reports with one and four workers. Both files were 426,246,666 bytes and had SHA-256 digest `7da0d1ff5379d6934811b00645b4e6ce9d75bbd1c51924f7ae9b0f95e44ade5e`. Persisted v1 JSON repeats evidence that can share storage in memory. A separate 33-spacecraft, nine-request check on two BEAM nodes on the same Mac matched the complete serial report. Physical multi-host throughput remains unmeasured.

For independent demand, append `--distinct-sites`, for example `6000 25 4 --distinct-sites`. This generates 25 different geographic targets with the same illumination requirements. With four workers and the test suite stopped, the planner evaluated all 150,000 pairs in 56.55 seconds with 685 MB peak process RSS. It found 976 opportunities and scheduled nine requests. A run concurrent with the test suite produced the same counts in 142.31 seconds with 670 MB peak RSS.

## Conservative screening for sampled windows

Pass `--screen-pairs` to the mission CLI or `include_samples: false, screen_pairs: true` to the library. The CLI flag selects compact evidence. Exhaustive evaluation remains available for complete model failure counts.

Built-in imaging and illumination both require positive elevation. The screen projects the spacecraft-to-site geometry onto the geodetic normal at the site. For spacecraft position `p`, site position `g` and outward unit normal `u`, it keeps samples where `p·u ≥ g·u`, allowing a rounding margin proportional to `|p| + |g|`. The site position includes its ellipsoidal height, including negative heights.

Only a consecutive run of possibly visible samples inside the request interval, with gaps within the declared limit, can support the requested duration. Equality at either time limit survives. If such a run exists, the ordinary evaluator processes the entire pair. This reasoning applies to sampled windows; the refined event-search path uses its original evaluator.

Screened reports record `sampled_pair_screen` with the exclusion reason and the number of samples in the request interval. Their evaluation counters describe model calls actually performed. The filter runs after payload/request preparation. Other models and custom providers use ordinary discovery, as do assets whose environment or geometry cannot be admitted by the screen.

Reproduce the comparison with the same fixture and add `--screen-pairs` for the second run.

```sh
MIX_ENV=test mix run dev/benchmark_sampled_fleet.exs 6000 25 4 --distinct-sites
MIX_ENV=test mix run dev/benchmark_sampled_fleet.exs 6000 25 4 --distinct-sites --screen-pairs
```

| 6,000 spacecraft, 25 distinct sites, four workers | Exhaustive | Screened |
| --- | ---: | ---: |
| Planning including propagation, seconds | 71.66 | 13.87 |
| Peak process RSS, decimal MB | 567 | 562 |
| Pairs screened out of 150,000 | 0 | 141,954 |
| Reported sampled model evaluations | 1,200,000 | 64,368 |
| Opportunities / scheduled requests | 976 / 9 | 976 / 9 |

These are individual M1 runs on the same code with compact output. The two runs returned the same pair status counts and the same digest of requests, opportunities, activities, selection decisions and remaining budgets (`252318c68d3c196158d07f4c0f1eab5e1cfa31acc421250f313a1e83eab095e4`). Failed-check evidence for excluded pairs is intentionally different. The coordinator reuses equal provenance received across batches using an index bounded to 512 entries.
