# Repairing a contested downlink

Three spacecraft request the same antenna. How much data actually leaves
the recorder if the provider cuts the grant in half? The advisory application
uses [one calendar](src/calendar.txt) in Rust and in the
[ground replay](../../packages/orbital_dynamics/test/contested_test.exs).
Each case starts from the same state. Never add their bookings together.

| Provider decision | Local interval, s | Delivered MB | Still stored MB | Request shortfall MB |
| --- | --- | ---: | ---: | ---: |
| Original | [150, 210) | 30 | 220 | 30 |
| Shortened | [150, 180) | 15 | 235 | 45 |
| Withdrawn | none | 0 | 250 | 60 |

## Run independently

Use Rust 1.91 or later and a host linker. From the repository root,
`tools/check_rust_consumers` and `tools/check_rust_consumers --git` run this
and all prior cases. For the calendar alone, choose `source=path` or
`source=git` below. Only provisioning the committed local Git source
needs a fetch. Neither mode uses a registry, Rustler, BEAM or a bench harness.

```sh
set -eu
root=$(pwd -P)
source=path
rev=$(git rev-parse HEAD)
work=$(mktemp -d)
cp -R examples/contested_schedule_consumer "$work/"
for file in frames resources; do
  cp "examples/propagation_replay_consumer/src/$file.820497600" "$work/contested_schedule_consumer/"
done
cd "$work/contested_schedule_consumer"
cp Cargo.toml.in Cargo.toml
for lib in optimization_search optimization_ranking mission_analysis_scheduling \
  contacts_contention contacts_capacity contacts_network campaign_feasibility \
  campaign_strategy replanning_repair data_storage_ledger data_storage_recorder; do
  name=orbital_$lib
  if [ "$source" = git ]; then
    echo "$name = { git = \"file://$root\", rev = \"$rev\" }"
  else
    echo "$name = { path = \"$root/crates/$name\" }"
  fi
done >> Cargo.toml
if [ "$source" = git ]; then
  GIT_ALLOW_PROTOCOL=file CARGO_NET_GIT_FETCH_WITH_CLI=true cargo fetch
else
  cargo generate-lockfile --offline
fi
cargo run --locked --offline --release -- --measure
```

## Clock and access

Use the [dated replay](../propagation_replay_consumer/README.md) at
820497600 seconds past J2000 TDB. Local zero is 1501 elapsed TAI seconds
after that origin. Count completed ten-second TDB cells by their recorded
TAI right edges. Every six cells advance the left visibility anchor by one.
At geodetic zero latitude, longitude and height, a positive elevation
requires terrestrial x above 6378.137 km. Greenwich samples 22 through 36
pass for leo_1. At each grant second, check the sampled position and two
synchronous positions rotated about terrestrial z by ±0.01 rad. These
represent prescribed companions roughly 70 km away. They have no separate
force integration. The absolute change in x is at most the position norm
times 1 − cos(0.01) + sin(0.01), less than 0.011 times the norm. The
conservative bound clears the mask throughout the grant. Local second 900
fails. Sampling does not certify continuous visibility.

The pre-service snapshot at row 119 (zero based) is within 1 µs of
1200 elapsed seconds and has 40.4000615052 Wh of 100 Wh. Use this as
admission evidence against a 20 Wh floor. The first reserve breach in
the source trace is row 237, after this calendar. Do not reuse final
inventory or combine the two dated epochs. The MB playback experiment
has its own preloaded recorder and RF rate. Observation service here
represents pointing time without new recorder writes.

## What the calendar tests

* The search scores ten points per priority unit and fifteen per slot.
  Starting at (1, 2), generation 1 violates the priority bound. Generation
  4 scores 55 but needs three 15 s slots. Generation 2 wins with 50.
  The winning priority weights red service and the winning slot count
  sets the revised duration within the provider limit.
* Each visit names an asset, site and half-open interval. The declared
  change between the two reference looks takes eight seconds of slew
  plus two of settling. The early blue look misses by one second. The
  late one fits exactly. Enumerating 32 subsets gives 16 red seconds
  (14 credited) and 8 of 10 blue seconds, worth 36. Demand can be served
  concurrently. This joint optimum says nothing about larger fleet routes.
* Antenna turnaround takes five seconds from the previous release at 145.
  Each bid needs all the available half station capacity. Of eight subsets,
  only the empty set and singletons fit. Score selects a ahead of b and c.
  Allocation is a recommendation. The calendar annotates refreshed offers
  and does not clip them. Change both endpoints together.
* At second 65, a failed observation and missed contact are separate
  realized inputs. The earlier lock is already in the accumulator when
  replacement starts. A later protected row would not automatically
  reserve time. Replanning filters blocked on leo_1 at [70, 80) because
  held on leo_2 occupies [10, 75). This conservative overlap rule ignores
  spacecraft identity. Different spacecraft can physically observe at the
  same time. Filtered offers leave no reason in the repair artifact.
  Equal observation scores prefer image over z. A semantic
  replacement link gives a precedence over high despite ranking scores
  of −93 and 397. The completed repair pays 100 per change and 0.01
  per second moved, with separate evidence penalties. Withdrawal cancels
  the contact. Greedy decisions have no global repair optimality bound.
* Check the revised observation and contact as a new strategy input,
  separate from the earlier locked commitment. Contact count and delivered
  volume are different metrics. A 25% volume floor admits both grants,
  a 100% floor admits neither. Equal scores prefer alpha by ID.
  The [strategy example](../campaign_strategy_consumer/README.md)
  checks a veto against a higher score. The shortened ground case also
  binds both branches to stale score terms. The registry mismatch precedes
  the volume failure at the strict floor and blocks even the lower floor.
* The accepted direct link runs at 4 Mbit/s with zero modeled light and
  processing delay. One decimal MB is 8,000,000 bits. The urgent attempt
  expires at 179, one second before a 15 MB bundle could finish. It books
  nothing. Retry the same inventory with the provider deadline. Only actual
  booked hops drive FIFO offers. A finish at the deadline counts. Neither
  a projected quantity nor a discarded worker result earns a second debit.

### Scenario inputs

| Input | Source and units |
| --- | --- |
| Search and visits | `visit` rows, red and blue demand 14 and 10 s, weights 2 and 1 after search, transition 10 s. Search bounds 1–2 priority and 1–3 slots, unit steps, 15 s slots. |
| Station | `grant` times in seconds, `capacity` available fraction, `bid` scores and required fractions. |
| Repair | `prior` times in seconds, horizon ends at 1000 s. Held score 5, observations and a score 10, high scores 500. Change cost 100, movement 0.01/s, pressure weight 1. |
| Service | `store` initial, capacity, requested and bundle MB. Projection allowance 500 MB, RF 4 Mbit/s, urgent deadline 29 s after opening, replay ends at 300 s. |
| Gates | Dated charge at 1200 s, reserve 20% of 100 Wh, completion floors 25% and 100% of the 60 MB request. |
| References | `case` endpoint and MB balances, `expect` selected visit IDs. |

Each language independently enumerates choices and replays deadlines,
balances and pairwise precedence. Discrete results, ticks and dyadic
volumes are exact. Allow 1e-9 absolute only for differently grouped
scores containing 0.01, comfortably above 100 binary64 ulps at 1000.
No tolerance changes a ranking or an eligibility decision.

Run the ground checks from the root with
`tools/test --jobs 1 --only-changed orbital_dynamics -- test/contested_test.exs --include integration`.
The two local worker VMs compare complete artifacts, change placement,
lose one computed result before delivery and explicitly repeat its input.
There is no persistent queue, automatic resume or durable station booking.
