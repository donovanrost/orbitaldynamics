# Which image can we deliver?

This advisory example compares three mutually exclusive collections from the
same initial state. The first opportunity normally returns the most science.
Raise the minimum charge from 50% to 73.5% and the second wins. Shorten the
station grant to 32 seconds and even the smallest product misses delivery.

## Run offline

From a full checkout, with a host linker and Rust 1.91 or later, run
`tools/check_rust_consumers` and `tools/check_rust_consumers --git`.
Both build separate downstream projects, audit the dependency trees, run
all cases and test this example. The latter provisions a fresh Cargo cache
from the local committed revision via Git. No BEAM, Rustler, service or
bench harness is needed. To keep just this project, start at the repo root
and run the following in a POSIX shell. Choose `source=path` for local paths
or `source=git` for a pinned checkout.

```sh
set -eu
source=path
root=$(pwd -P)
project=$(mktemp -d)
cp -R examples/mission_planning/. "$project/"
cd "$project"
cp Cargo.toml.in Cargo.toml
rev=$(git -C "$root" rev-parse HEAD)
for lib in events_access j2 attitude_slew attitude_vehicle \
  link_pass data_storage_recorder data_storage_ledger \
  campaign_feasibility resources_energy optimization_ranking
do
  if [ "$source" = git ]; then
    echo "orbital_$lib = { git = \"file://$root\", rev = \"$rev\" }"
  else
    echo "orbital_$lib = { path = \"$root/crates/orbital_$lib\" }"
  fi
done >> Cargo.toml
if [ "$source" = git ]; then
  GIT_ALLOW_PROTOCOL=file CARGO_NET_GIT_FETCH_WITH_CLI=true cargo fetch
else
  cargo generate-lockfile --offline
fi
cargo run --locked --offline
cargo test --locked --offline
cargo run --release --locked --offline -- keepout --measure
```

The last invocation reports medians over 101 runs of one case after parsing.
For peak RSS on macOS, use `/usr/bin/time -l target/release/mission_planning keepout --measure`.
Stage timers cover propagation and windows, pointing, radio and resource checks.
The total also includes shared mount and radio setup and ranking. Stage medians need not add to the total.

## Inputs and decisions

[Nominal](scenarios/nominal) is a synthetic numeric table. Each other file
replaces one named row. The two site triples give latitude, east longitude
and mask at zero height. Dwell times follow chronological target windows.
The supplied cases assume three complete pairs, equatorial geometry and
one eligible clock. Antenna pattern rows give peak dBi, width in degrees and
floor dBi. The common mount maps body to both payload and antenna. The
ground checks the supplied ellipsoid, rotation rate and scan against the
public synthetic model and rejects incompatible values. Invalid model data or failed solvers stop the example.
The transmission clock is checked once before considering any opportunity,
even when every slew would miss its deadline.
A refused slew, a dwell outside the guarded window or a missing subsequent
contact excludes just that option. The report retains the leg and reason.
All five cases have positive observed RF margin (at least 5.55 dB).
The mask and acquisition time limit usable service within each grant.

| Quantity | Convention and scope |
| --- | --- |
| Orbit | The [access example](../access_windows_consumer/README.md) supplies the J2 case. EME2000 km and km/s, μ 398600.4418 km³/s², J2 0.00108262668, radius 6378.137 km and inverse flattening 298.257223563. RK4 advances 10 s at a time. Hermite anchors every 60 s span 0–18600 s. |
| Time and Earth | Seconds from nominal J2000 TDB. Inertial to fixed uses a passive Z rotation at 7.292115e−5 rad/s from zero. No UT1 corrections, precession, nutation or polar motion. |
| Access | Target 30° E, station 60° W. Discard clipped windows and fail on search issues. Use a 60 s scan with 1 ms refinement and a 1 ms guard around collection. Negate and normalize the inertial site-to-spacecraft ray for spacecraft pointing. Use the reported geometric elevation in degrees and range in km. |
| Attitude | Active scalar-first Hamilton body-to-inertial quaternions. The +Y initial look is a reference stand-in independent of the orbit. Project inertial −Z for roll. Both mounts rotate −90° about Y from body to payload, so body +X is the boresight. |
| Actuation | Rest-to-rest, hold before slew. Aligned wheels, diagonal inertia (2,3,4) kg m², each 0.2 N m s and 0.1 N m with 10% and 20% headroom respectively. Total inertial momentum stays zero, with no disturbance. Caps use degrees/s and degrees/s². |
| Sensor | Hold the midpoint look inertially during collection. Check 101 evenly spaced directions including both endpoints against the half field of view. This sampled check supports only the short dwells shown. The optional bright direction is fixed at inertial azimuth 120° in the equatorial plane. |
| Radio | Complete the second slew by station rise. Hold the full-window midpoint look through set. Rotate both antenna mount axes and boresight into EME2000. The station tracks ideally with +X along inertial north. Gaussian peak/width pairs are 6 dBi/120° and 12 dBi/30°, floor −25 dBi, matched circular polarization, 1 dB line loss, vacuum and fixed 250 K noise. |
| Service | One net bit/symbol, roll-off 0.25, 5 MHz bandwidth, 2 dB Es/N0 threshold plus 1 dB margin, zero other losses. Solve at up to 10 s spacing with 1 ms tolerance and 2 s acquisition per closure. Re-solve the assigned prefix of the first subsequent full station window. Only half-open usable intervals feed FIFO at net bit/s. |
| Storage | Initial bits dated at zero drain first. No extra read or write caps. Overflow rejects incoming product bits. One decimal MB is 8,000,000 bits. Product shortfall includes both lost and still queued bits. |
| Energy | The four net watts are idle, slew including settling, collection and granted downlink including acquisition. Multiply by duration in seconds and divide by 3600 for signed Wh. These are illustrative bus balances after generation, independent of RF output. No eclipse or battery dynamics. |

The whole-window potential must cover the requested product. Independently,
the product must fit, pass pointing checks and actually be delivered in
full after backlog. All charge samples must meet the floor. Rank eligible
plans by integer requested science bits, breaking ties by generation order.
Ground local search maps seed, decrease and increase to east-1, east-2 and
east-3 in that order. The grant is a station time cap, with no competing
booking optimizer. These results carry no command or approval authority.

| Case | Winner | Evidence for east-1 |
| --- | --- | --- |
| nominal | east-1 | 685.196 Mbit potential, 177.999 Mbit allocated, 110 Mbit delivered including 10 Mbit initial inventory. Nothing remains. |
| battery | east-2 | Charge margin −0.007088 at 5039.392 s. The second option retains +0.002406. |
| recorder | none | With 195 Mbit initially, 95 Mbit overflows, 5 Mbit of product remains alongside 17.001 Mbit of initial inventory. |
| keepout | east-1 | The direct route enters the 8° cone. A clear 53.544 s detour fits. The search tests 40 candidates and cannot prove global impossibility. |
| contact | none | About 30 Mbit delivered including the backlog. About 80 Mbit of product remains. |

## How the interfaces fit together

The application prepares the vehicle, common mount and radio once per run.
Each candidate supplies its own hold and transition to the radio. The full
pass and the assigned prefix use the same geometry callback. The following
choices belong to this scenario.

| Boundary | What the caller supplies and why |
| --- | --- |
| Orbit to access | Sample the J2 coast at the ground replay cadence. Bind Hermite anchors to EME2000 and a local clock with constant rotation. The nominal origin does not require dated Earth orientation data. Expand each site triple with the common ellipsoid and zero height. |
| Access to pointing | Keep only complete crossings, check search issues and enforce the bracket guard. Convert the site-to-spacecraft array in km to a spacecraft-to-site unit vector for both slew and link geometry. |
| Mount and attitude | Check the body-to-payload quaternion once. Use it with the roll reference for each pose. The antenna triad’s third axis is also the sensor boresight in body coordinates. Rotate the triad at each probe and construct the ideal north-tracking ground axes only for this equatorial case. Endpoint rates are zero vectors in degrees/s. The hold checks use degree samples directly. There is no controller requiring radians. |
| Wheels | Expand diagonal inertia and flat motor ratings into shared hardware in +X, +Y, +Z order. Both rest-to-rest legs use the same conserved zero inertial momentum. Check the ordered axial momenta at the handoff. A redundant array would need its individual wheel state, including any null bias. |
| Link to recorder | Turn usable grant intervals into ledger offers with matching playback caps. Bind product and contact IDs and initial FIFO inventory here. The full offer remains separate from the grant and actual delivery. |
| Energy to campaign | Advance the bounded battery once per signed Wh change and pass before/after charge fractions directly to feasibility. Map the first limiting position back to an activity boundary. Net watts alone give no separate generation, load or circuit inputs for a platform power replay. |
| Feasibility to ranking | Pass potential in bits and convert requested bits to decimal MB with the recorder helper. Apply the additional pointing and delivery gates, then rank integer scores in generation order. Refusals retain their original slots in the report. |

## Verification and limits

[Tests](tests/mission.rs) check crossing signs and a halved scan, sampled
direct and repaired paths, independent midpoint service integration,
energy arithmetic, event order, recorder balance and source conservation.
Finer root tolerance cannot recover an excursion missed between samples.
See [NAIF Geometry Finder, p. 51](https://naif.jpl.nasa.gov/pub/naif/self_training/individual_docs/25_geometry_finder.pdf#page=51).
These tolerances describe reproducibility of the synthetic interpolant.

[Regression rows](expected/results.txt) are test outputs only. Each block
starts with case and winner. The next three lines contain ID, status,
collection and downlink routes, target bounds, collection bounds, station bounds, grant
end, both slew durations, maximum pointing error in degrees, minimum SOC
margin and its epoch, then minimum observed full-pass RF margin in dB. Remaining fields in bits are potential, allocated,
delivered, remaining, peak, product generated/rejected/overflow/delivered/
remaining, initial delivered/remaining and product shortfall. Times are
seconds. Run `cargo run --locked --offline -- --summary` to inspect these rows.
A refused row lists ID, refused, leg and diagnostic. Both sides also test
[insufficient transition time](expected/deadline.txt) with 20000 s settling,
and mixed window and contact refusals with one surviving opportunity.
Compare categories exactly and numbers within 1e−8 absolute plus
1e−12 relative. Repeated runs of the same build must match exactly.

From the repository root run the separate [ground replay](../../packages/orbital_dynamics/test/mission_replay_test.exs)
with `tools/test --jobs 1 orbital_dynamics -- test/mission_replay_test.exs --include integration`.
The default test also runs locally. The integration test uses two loopback
BEAM nodes with matching builds, changes placement and publication order,
loses an unpublished result and explicitly retries it. Compare complete
ground artifacts and IDs exactly. Shared kernels establish parity. The
ground RK4 and the independent checks above provide separate evidence.
No physical multi-host or persistence test is implied.
