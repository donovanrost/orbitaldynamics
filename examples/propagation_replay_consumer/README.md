# From an environmental arc to battery reserve and recorder service

Two 6000 s Earth-centred EME2000 arcs start at 0 and 820497600 seconds
past J2000 TDB. The question is whether a fixed panel can maintain 20 Wh
through eclipse, and how much data the spacecraft retains after a sampled
Greenwich pass. This is an offline planning example with synthetic inputs.

## Run with Cargo

Use Rust 1.91 or newer and a host linker. From the repository root,
`tools/check_rust_consumers` and `tools/check_rust_consumers --git` stage
the standalone examples, check their dependency trees and run this one's
tests. For just this application use the following, setting `source=git`
to pin the committed local revision. Only the initial Git provisioning
uses Cargo fetch. Neither mode needs a registry, BEAM or a benchmark harness.

```sh
set -eu
source=path
root=$(pwd -P)
rev=$(git rev-parse HEAD)
work=$(mktemp -d)
for name in body_gravity_consumer earth_frame_consumer propagation_replay_consumer
do
  mkdir "$work/$name"
  cp -R "examples/$name/src" "$work/$name/"
done
cd "$work/propagation_replay_consumer"
cp "$root/examples/propagation_replay_consumer/Cargo.toml.in" Cargo.toml
for name in orbital_astro_forces orbital_astro_surface_forces orbital_astro_ephemeris \
  orbital_astro_numerical orbital_trajectory orbital_orientation orbital_events_access \
  orbital_mission_analysis_power_loop orbital_mission_analysis_power_balance \
  orbital_mission_analysis_solar orbital_mission_analysis_timeline
do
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
cargo run --release --locked --offline
cargo test --locked --offline
```

## What advances the state

The [force plan](../body_gravity_consumer/src/scenario.rs) uses the
[prepared analytic and DE440s inputs](../body_gravity_consumer/README.md).
A 250 kg vehicle starts at (7000, 0, 0) km and (0, 7.55, 0) km/s.
Point gravity precedes rotating exponential drag, differential Sun then
Moon gravity and finite-disk cannonball pressure using that same Sun.
The maximum DOP853 step is 60 s with room for 4096 retained segments.
Both arcs take 107 accepted steps, zero rejected, 2 initial, 1332 stage
and 348 dense RHS evaluations. Each of the four shadow contacts is a
solver boundary. Events independently publishes obscuration and umbra.

Use the [synthetic Bulletin A publication](../earth_frame_consumer/README.md)
with its bias and CIP interpolation, subdaily corrections disabled and
predicted rows rejected. Its daily offsets are 32 and 37 s respectively.
These TDB inputs need no UTC label lookup. Each forward velocity includes
the time derivative of the terrestrial rotation, including pole motion.
The inverse uses the same prepared rates. This is the CIO convention in
[IERS Conventions chapter 5](https://iers-conventions.obspm.fr/content/chapter5/icc5.pdf).

Greenwich here means geodetic latitude and longitude zero, WGS84 height
zero and a 0° elevation mask. A second site at 80° north sees no pass.
The 101 emitted anchors feed linear boundary estimates and a separate
Hermite search. The dense search uses an EarthView with a relative TDB
clock. Only the left anchor controls assignment for each following
minute. This sampled policy can miss short excursions and grants no
guarantee of continuous visibility.

The 600 half-open intervals have edges at 10 s TDB increments. Convert
each split epoch to elapsed TAI from the start, then convert each TAI
midpoint back to TDB for position and Sun. The two durations differ from
6000 SI seconds by about 2 µs. A held identity body-to-inertial quaternion
is a reference stand-in. A −Y panel of 0.3 m² and efficiency 0.25 receives
1000 W/m² before projection and finite-disk shadow. The bus efficiency is
0.8. Load is 50 W. The 100 Wh store starts at 50 Wh with charge and
discharge efficiencies 0.9 and 0.8. Reserve crossing is interpolated
within the first adverse row and the reported margin is that row's
minimum minus 20 Wh. A lit control removes only occultation. Physical
violations advance state. A missing load rejects the proposal before
commit and the same interval is retried.

The 100000 bit recorder starts at 8 bits and writes 3 bit/s. An assigned
8 bit/s net offer is capped at 2 bit/s by the transmitter. Write and
read limits are 6 and 4 bit/s. No exclusive playback is requested.
A no-service control accumulates more data. Neither service nor illumination
is taken from a reference file.

## Results

| Start TDB (s) | Visible anchor indices | First reserve crossing (elapsed TAI s) | Final Wh | Fully lit control Wh | Final bits, rounded |
| --- | --- | --- | --- | --- | --- |
| 0 | 75–88 | 2378.193734 | 18.44760 | 56.21252 | 16328 |
| 820497600 | 22–36 | 2375.043542 | 18.49272 | 56.25923 | 16208 |

In both cases the first reserve breach occurs in interval 237. Turning
off occultation keeps the store above reserve throughout. The second
pass has one additional minute of sampled service. At 2 bit/s this
accounts for the 120 bit difference.

## Independent references

From the repository root, with the Astro test dependencies provisioned,
Python 3.12, PyERFA 2.0.1.5 and NumPy 2.4.6, regenerate into a scratch
directory. The two one-second exports and midpoint inputs stay there.

```sh
out=$(mktemp -d)
example=$PWD/examples/propagation_replay_consumer
(cd packages/orbital_astro && MIX_ENV=test mix run "$example/export.exs" "$out")
python3 "$example/reference.py" "$out"
for f in "$example"/src/expected.*.csv "$example"/src/frames.* \
         "$example"/src/events.* "$example"/src/resources.[0-9]*
do
  cmp "$f" "$out/$(basename "$f")"
done
```

[The exporter](export.exs) uses Numerical.reference and Tree.scalar.
Each expected file contains elapsed TDB seconds and six state components,
including four off-grid queries. Frame rows contain ITRF km and km/s.
[The oracle](reference.py) evaluates full geocentric ERFA dtdb and
XYS06A, interpolates the five daily rows on the TAI axis and differentiates
the rotation by Richardson extrapolation. Greenwich elevation uses
[local up and horizontal range](https://gssc.esa.int/navipedia/index.php/Transformations_between_ECEF_and_ENU_coordinates).
It bisects crossings on four-point interpolation of 1 s scalar states.
For illumination it forms apparent angular radii and the sum of the two
circular segments in the overlapping disks. It integrates Wh and bits
independently over the supplied elapsed edges.

Each events row contains first and last visible anchor indices, linear
rise and set, dense rise and set with the ground clock, the same pair with
full ERFA time, four contact offsets, then first reserve row, elapsed TAI
crossing and signed Wh margin. Resource columns give elapsed TAI end,
visible fraction, generation W, stored Wh and stored bits. Row indices
start at zero. The two partial-light midpoints are near 615 and 2665 s.

| Check | Absolute bound unless stated |
| --- | --- |
| Scalar position and velocity | 1e−6 km and 1e−9 km/s |
| Velocity from centred position difference | 2e−9 km/s at 300 s, 0.01 s half-step |
| Prepared terrestrial position and velocity | 2e−8 km and 2e−11 km/s |
| Inverse round trip | 1e−9 km and 1e−12 km/s |
| Full ERFA, including TDB convention | 3e−6 km, 3e−9 km/s and 5e−6 s |
| Access edges within each policy | 1 ms and 1e−6° refined mask residual |
| Solver contacts and dense eclipse product | 2 µs and 100 µs |
| Visible fraction | 1e−7 with exact class |
| Power, energy and bits | 1e−9 absolute plus 1e−9 relative |
| Reserve crossing and margin | 1 µs and 1e−9 Wh |

The full ERFA comparison separates the effect of the TDB series by
repeating the rotation at common TT. Both calculations interpolate
UT1−TAI and pole offsets over the same four daily nodes. At the later
epoch a half-ulp of projected UT1 is about 60 ns or 31 µm at this radius.
Repeating the comparison with common TT and the same UT1 projection
bounds the combined interpolation, CIP approximation and rotation rate
residual by the prepared terrestrial limits above. The derivative uses
12 and 24 s half-steps on the continuous clock to avoid differencing
rounded UT1 labels.

The observed clock difference peaks at 3.55 µs. Allowing 5 µs gives
about 2.55e−6 km at 7000 km through Earth rotation (7.2922e−5 rad/s).
The observed velocity difference of 1.83e−9 km/s or less scales to
2.58e−9 km/s at 5 µs. Adding UT1 rounding and the prepared residuals
leaves both within the table limits. The initial screening ceilings of
2e−5 km and 3e−8 km/s are looser than these acceptance limits. The nearest
partial-light midpoint is over 0.6 s from a contact.

The velocity check allows for central truncation of about 2e−10 km/s
and cancellation at a 7000 km position. The Hermite position error scale
over 60 s is about 0.3 m for this orbit. Root brackets apply to their
own interpolant. Exact comparisons across placements require the same
build. See the [full force trace](../body_gravity_consumer/README.md)
and [solver checks](../numerical_consumer/README.md) for the separate
stage, rejection, error priority and unsupported-input checks.

## Ground ownership and limits

Run the [study](../../packages/orbital_studies/test/propagation_replay_test.exs)
and [resource](../../packages/orbital_mission_analysis/test/propagation_replay_test.exs)
checks with `tools/test --jobs 1 --only-changed studies -- test/propagation_replay_test.exs`
and the same command with `mission_analysis`. OTP owns placement, study
artifacts, retries, budgets and publication. The study uses one prepared
Sun per arc. The resource test supplies a generation callback because
SolarArray expects absolute state epochs while the store uses elapsed
time. That callback takes the scalar battery path. The station adapter
accepts anchors. Retained ground search and eclipse detection stay with
Events pending dense-source dispatch and separate event verification.

Astro retains provider preparation, unsupported force orders and clocks,
multiple occultors, custom callbacks, RK4, maneuver and variational paths.
These require different input, derivative or discontinuity contracts.
Empirical atmosphere needs weather and model provenance. Fleet and
continuation need separate batching and checkpoint evidence. The [platform replay](../platform_illumination_consumer/README.md)
checks prescribed motion, structural shadows and screened thermal
coupling. Attitude owns articulated commands. Mission Analysis retains
provider ordering and feedback policy outside this fixed-panel store. The [coupled replay](../resource_replay_consumer/README.md)
checks those storage and thermal interactions separately. Generic access
and TEME are covered by the [station example](../access_windows_consumer/README.md).
No deployment, flight or multi-host performance claim follows.
