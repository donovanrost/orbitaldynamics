# Denbora time and chronology study

**Recommendation for review.** Preserve split labels at scientific
boundaries and integer timestamps for freshness. Resolve civil time with
a named publication. Use a checked hifitime adapter for callers that need
interoperability. Keep the library optional and private to the adapter.

The strongest argument for this division is a navigation decision. The
[experiment](experiments/chronology/navigation.rs) evaluated a real estimate
one nanosecond before expiry, at expiry and one nanosecond after it. All
three instants became the same absolute floating-point GPS second.
Reconstructing the last instant from that value made stale data appear
valid. The integer path preserved all three instants and the decision.

## Smallest useful interface

Keep four operations separate. Only the first needs a civil time service.

1. **Resolve a dated label.** Retain the original scale, origin and exact
   parts. Resolve a physical instant onto a continuous axis such as TAI
   with an explicit conversion context. Preserve which publication,
   time model and observer supplied the answer. Return a coverage or
   ambiguity error if the available evidence cannot resolve the label.
2. **Measure an interval.** Subtract compatible coordinates before
   projecting to a model's floating-point seconds. For elapsed SI time
   on the TAI axis, convert both endpoints first. A solver trial may
   move backward. It cannot advance a monotonic clock or commit state.
3. **Correlate a reading.** Map a counter value and its clock, reset
   generation and calibration revision to a bounded physical time window.
   Check sample coverage across the entire window. Leave the decision
   about using a covered estimate to the navigation or resource owner.
4. **Export a value.** Require exact representability for interchange
   unless the caller explicitly requests a lossy projection. Preserve
   the original label beside any projected coordinate. A change of model
   requires a new calculation and an identified result.

For a portable caller, the [prototype](experiments/chronology/lib.rs)
uses the existing GPS tag directly.

```rust
let window = correlation.resolve(reading)?;
window.check(navigator.tag())?;
let (reading, earliest, latest) = window.evidence();
```

A specialist who already has an exact GPS fix can request the external
epoch with `TaiFs::from(fix_time).split()?.exact_epoch()?`. The ordinary
caller needs no external library. Keep conversion evidence with the
prepared data and checkpoint. The prototype tests the arithmetic and
clock identifiers. A complete serialized context is still a design task.

## Current clocks and ownership

| Boundary | Representation and contract |
| --- | --- |
| [Foundation Epoch](../../packages/orbital_foundation/lib/orbital/foundation/epoch.ex) | Integer floor seconds from 2000-01-01 noon **in the named scale**, plus 0 to 10¹⁵ − 1 femtoseconds. Elixir integers have no fixed machine width. Check the receiver's limits before narrowing. The exact map retains both parts. |
| [Civil UTC](../../packages/orbital_foundation/lib/orbital/foundation/utc.ex) | Modified Julian day, second within that day and femtoseconds. A positive leap can add second 86400. The ordinary UTC coordinate counts 86400 labels each day. Historical rate segments and deleted seconds need the civil resolver. |
| [Orientation](../../crates/orbital_orientation/src/time.rs) | Split UTC, TAI, TT or TDB labels. Input whole seconds have magnitude at most 2⁵². Elapsed time uses an i128 femtosecond difference on TAI. UTC resolution requires a supplied table. |
| [Trajectory](../../crates/orbital_trajectory/src/ephemeris.rs) | Same split bounds. J2000 and dated relative clocks record a scale. Local coordinates have no absolute date. A provider can match an original split knot even when it cannot use the projected value for interpolation. |
| [Integration](../../crates/orbital_astro_numerical/src/lib.rs) and [ephemerides](../../crates/orbital_astro_ephemeris/src/lib.rs) | DOP853 advances elapsed coordinate seconds. Force stages receive projected absolute model seconds. Ephemerides take TDB seconds past J2000. Callback order and physical clock order can differ. |
| [Navigation](../../crates/orbital_estimation_navigation/src/lib.rs) and [estimate tags](../../crates/orbital_foundation_estimate_tag/src/lib.rs) | GPS is signed i64 nanoseconds from 2000-01-01 noon GPS. Scenario is u64 nanoseconds from a caller-supplied GPS origin. Mapping the two signed extremes spans the full unsigned range. A present instant before that origin is refused. Missing data has no meaningful sample time. |

OTP should continue to pin datasets, distribute prepared contexts and
persist the original evidence for replay. A retry must use the same
context even when a newer table or calibration becomes available.
Earth orientation needs its own source, span, interpolation policy and
prediction policy. The [daily records](../../crates/orbital_orientation/src/rows.rs)
carry UT1 − TAI, polar motion and celestial offsets. The ground check
refused UT1 without a supplied correction. No Earth orientation data
was inferred from a leap table.

## Results

### Precision, origin and range

The [host comparison](experiments/chronology/main.rs) uses the current
trajectory and orientation crates. At second 536500800, labels one
femtosecond apart projected to the same absolute binary64 value. The
trajectory API retained the original and refused the lossy projection.
A relative clock based at the first label recovered the gap exactly at
the split boundary. A different origin was rejected. Fractional shifts
of ±0.5 fs rounded away from zero to ±1 fs. Negative one femtosecond
normalizes to second −1 and fraction 999999999999999.

The [hifitime duration implementation](https://github.com/nyx-space/hifitime/blob/2009fea59c1f35d5d14d3af3b022886674d6cec8/src/duration/mod.rs)
has a one-nanosecond grid spanning ±103407943680000000000000 ns. Its
total-nanoseconds constructor saturated one nanosecond outside each
limit. The adapter checks the bounds **before** conversion. It refused
both trajectory extremes, both i128 extremes and one femtosecond beyond
each external endpoint.

For TAI, add 3155716800 seconds to translate the project's noon origin
to hifitime's 1900 origin. Divide signed femtoseconds by 1000000 with
Euclidean division. Keep the nonnegative remainder beside the floor
epoch. The pair recovers the original exactly. Exporting a bare epoch
or GPS timestamp with a nonzero remainder returns a precision error.
This allows exact storage of a finer label without implying that external
calculations can use the residual.

GPS labels at the project's origin correspond to TAI +19 seconds relative
to noon TAI. The external GPST count starts on 1980-01-06 and therefore
needs 630763200 additional seconds. Both directions agreed at the i64
extremes, one nanosecond before the external origin, and −1, 0 and +1 ns
around the project origin. Use the signed duration path. An unsigned
nanosecond parameter cannot express the pre-origin case.

### UTC insertion and publication

[IERS Bulletin C 52](https://hpiers.obspm.fr/iers/bul/bulc/bulletinc.52)
gives the independent sequence for the end of 2016. TAI − UTC went from
36 to 37 seconds. From 23:59:59 to midnight the UTC coordinate advanced
one second while TAI advanced two.

- Foundation preserved 23:59:60 plus one femtosecond through TAI and back.
  It rejected projection onto an ordinary UTC label. Orientation likewise
  reported a civil discontinuity for that TAI instant and refused a UTC
  conversion with an empty publication.
- Direct [Gregorian construction](https://github.com/nyx-space/hifitime/blob/2009fea59c1f35d5d14d3af3b022886674d6cec8/src/epoch/gregorian.rs)
  in hifitime 4.3.3 returned 23:59:59 for the inserted second. Subtracting
  the two ordinary UTC endpoints directly gave one second. Converting them
  to TAI durations first gave two. The two ordinary endpoints agreed
  exactly with the adapter.

The driver checks the bytes of the [Foundation test publication](../../packages/orbital_foundation/test/support/Leap_Second.dat).
Its header names IERS Bulletin 72, with expiry on 2027-06-28. Its SHA-256
is `6cb6f5d4b819f2e568e25db4b0b26d89dedf031fdffb18bc94d40f4e94e268d7`.
The [ground probe](experiments/chronology/ground.exs) pins those same bytes.
[Foundation planning](../../packages/orbital_foundation/lib/orbital/foundation/leap_seconds.ex)
extrapolates the last offset at expiry. Record that distinction. A caller
requiring published coverage should refuse extrapolation explicitly.
The external library used its built-in history for the comparison only.

### Time models

TT was exactly TAI +32.184 s in both implementations. The
[Foundation model](../../packages/orbital_foundation/lib/orbital/foundation/time_scale.ex)
and Orientation agreed on every split TDB result below using the
geocentric Circular 179 approximation. Each TAI input has the additional
fraction 0.123456789 s.

| Whole TAI seconds | hifitime TDB minus Circular 179, µs | Circular 179 inverse residual, fs |
| ---: | ---: | ---: |
| −1 | +23.053009299 | 32 |
| 0 | +23.053676293 | 32 |
| 536500800 | −29.842343367 | 15 |

These are differences between models on three inputs. They do not rank
physical accuracy. Preserve the selected model identifier and coverage,
including any observer or prepared ephemeris. Existing [ground tests](../../packages/orbital_foundation/test/orbital/foundation/tdb_test.exs)
compare alternative models against independent PyERFA fixtures.

### Freshness, correlation and replay

The navigator started at GPS nanosecond 536500800000000000. Four
one-minute predictions with no new fix changed the sample time while
retaining expiry five minutes after the original fix. A query more than
a minute ahead of the last commit can fail the prediction horizon while
the tag still covers it. A query before the sample is early and has no age.

| Relative to expiry | Age from latest commit | Navigation | Exact scenario tag |
| --- | ---: | --- | --- |
| −1 ns | 59999999999 ns | Accepted | Covered |
| 0 | 60000000000 ns | Accepted | Covered |
| +1 ns | 60000000001 ns | Expired | Outside |

Absolute GPST seconds rounded all three to 1167264300. The integer
adapter preserved every nanosecond. Inclusive tag validity is specific
to this channel. The [resource caller](../../crates/orbital_resources_shadow_observation/src/lib.rs)
also checks upper clock bounds, channel age and separate exclusive
decision deadlines.

The counter experiment uses an unwrapped u64 tick, a closed calibration
span, a GPS anchor, positive integer nanoseconds per tick and a symmetric
uncertainty bound. Checked multiply, addition and both window endpoints
must fit. The same tick under a revised anchor moved from exact expiry
to one nanosecond late. Replaying the old reading with that calibration
failed the revision check. The original mapping reproduced its evidence.
A reset generation mismatch, uncovered tick and arithmetic overflow were
also refused. A ±1 ns window centered on expiry was inconclusive.

These checks assume immutable revision identities. Device-specific
rollover, fractional drift, uncertainty growth and the authority to
publish a calibration remain outside this experiment. Flight use would
also require timing and fault evidence on the intended hardware.

## Reproduce and review

The [driver](experiments/chronology/run.sh) stages a temporary Cargo
project with a [locked dependency graph](experiments/chronology/chronology.lock).
It pins [hifitime 4.3.3](https://github.com/nyx-space/hifitime/blob/2009fea59c1f35d5d14d3af3b022886674d6cec8/Cargo.toml)
under MPL-2.0 with default features disabled. Run from the repository
root with rustup, shasum, Rust 1.91.0 and 1.100.0, and the
`thumbv7em-none-eabihf` target installed on 1.100.0.

```sh
sh docs/architecture/experiments/chronology/run.sh --fetch
sh docs/architecture/experiments/chronology/run.sh
```

Only initial registry preparation needs network access. For the ground
comparison, prepare the Foundation test profile and include the optional
Elixir witness.

```sh
tools/test --only-changed --jobs 1 orbital_foundation -- \
  test/orbital/foundation/epoch_test.exs test/orbital/foundation/utc_test.exs \
  test/orbital/foundation/gnss_time_test.exs test/orbital/foundation/tdb_test.exs \
  test/orbital/foundation/leap_pin_test.exs
sh docs/architecture/experiments/chronology/run.sh --ground
```

Both host toolchains produced identical output on Apple Silicon. Foundation
matched ten exact rows. The portable library type-checked on Thumb with
and without hifitime. This excludes host orientation and trajectory and
does not establish target linkage, execution or resource limits. Review
the dependency policy, license and deployment requirements before any
adoption. The experiment can be removed without changing the workspace,
bindings, clock data or stored artifacts. Exercise the context with moving
frames and a downstream orbit caller before fixing a public API.
