# Numerical batches and evidence

Fleet discovery and propagation need a numerical interface whose input identity survives
packing, batching and backend selection. The [discovery measurements](refined_fleet_scaling.md#decision-record--cpu-and-gpu-discovery-backends)
support retaining Elixir as the reference implementation and making bounded Rust CPU calls
an explicit selection. Backend selection belongs to the prepared session. A propagation
interface can adopt this contract before measurements of spherical-harmonic gravity and
the state transition matrix select an implementation for those forces.

## Coordinate and work identity

Bind the central body, origin, reference frame, time scale, environment provider and configuration,
and layout version in a session descriptor. The origin, frame and time scale describe separate
properties, as in the OEM metadata in [CCSDS Orbit Data Messages, table 5-2](https://ccsds.org/publications/allpubs/entry/3073/).
Validate each incoming state's frame and epoch against the descriptor before using a prepared
rotation. Epochs are seconds since J2000 on the declared scale. A caller requesting a different
scale or frame must transform its inputs explicitly.

Represent repeated inputs with a state table, a configuration table and an ordered work list.
The position in the work list is the stable result index, including duplicates. A malformed
table or out-of-range index is a batch error. A domain failure is a result at the affected
index. A known mask distinguishes an unavailable margin from a known failing check.
Each column declares its unit, tolerance and comparison. Equality can pass an inclusive
constraint and fail a strict one. Apply the same physics to rich evidence for a selected
item and numerical results for a scan.

For fleet propagation, bind force and integrator configuration to the configuration table.
Use km, km/s and seconds. Declare the layout of any STM explicitly, including row/column
order and the mixed position/velocity derivative units. Each output belongs to an input
trajectory and requested epoch. An integration failure must retain that association. Existing
batched J2 propagation provides a workload for this design. High-degree gravity with an STM
still needs its own matched Elixir, native and tensor benchmark.

The [numerical propagation interface](../../../orbital_astro/docs/numerical_propagation.md) defines the Cartesian state and work buffers, validity column and continuation contract.

## Illumination layout

The indexed interface accepts up to 4,096 work items, 8,192 states and 4,096 prepared sites.
Each work item contains three big-endian u32 indices for the current state, site and previous
state. The largest u32 denotes an absent previous state. The BEAM caller owns the immutable
inputs. The native function allocates its output binary and transfers ownership to the BEAM.

| Table | Big-endian fields in storage order |
| --- | --- |
| State | 16 f64 values. Terrestrial position (km), terrestrial unit Sun direction, epoch (s), nine row-major entries of the inertial-to-terrestrial rotation. |
| Site | 20 f64 values. Unit surface normal, terrestrial origin (km), occulting radius (km), tangent of solar angular radius, solar flux (W/m²), mirror area (m²), reflectivity, transmission, minimum elevation (deg), solar angular radius (deg), signed tangent of reflected-axis bias (negative across azimuth), maximum solar elevation (deg), maximum incidence (deg), maximum tracking rate (deg/s), mirror dimension (m), target radius (km). |
| Result | One status byte, two u16 masks (known and passing), 20 geometry/optics f64 values, tracking rate and 9 f64 margins. Geometry directions and normals in this result are inertial. The last geometry value is the region-mean contribution in W/m². Mask bit zero describes the first margin. A masked margin's payload is ignored. |

| Bit | Margin | Unit | Absolute tolerance |
| ---: | --- | --- | ---: |
| 0 | Elevation minus solar angular radius (strict positive) | deg | 1e-9 |
| 1 | Elevation minus requested minimum | deg | 1e-9 |
| 2 | Maximum site Sun elevation minus site Sun elevation | deg | 1e-9 |
| 3 | Cylindrical-shadow clearance | km | 1e-8 |
| 4 | Norm of Sun plus target direction minus the specular degeneracy threshold | 1 | 1e-14 |
| 5 | Maximum incidence minus incidence | deg | 1e-9 |
| 6 | Known tracking guard (one when known) | 1 | 0 |
| 7 | Maximum tracking rate minus sampled rate | deg/s | 1e-9 |
| 8 | Small-mirror headroom relative to nominal image diameter | ratio | 1e-12 |

Bits 1–8 use inclusive nonnegative comparisons when known. A missing or
degenerate prior normal makes the tracking guard and tracking margin unknown.
Shadow and the site target are handled separately. Geometry/domain errors zero both masks.
Wire status 1 identifies invalid current geometry, 2 invalid prior geometry and 3 invalid
site constants. The typed wrapper keeps preparation failures such as a frame mismatch.

The typed boundary is `Orbital.Reflector.Models.Illumination.evaluate_indexed/5`.
Use `batch_descriptor/1` for the coordinate binding and `margin_columns/0` for the
ordered names, units and event tolerances. Indicate which work indices need evidence.
The compatibility callbacks retain the original all-or-error result shape.

A caller can cancel between batches. A submitted native call can finish after its worker
exits. It owns no mutable mission state. A one-item call can use the normal scheduler.
Larger batches run on a dirty CPU scheduler. The optional coalescing server remaps each caller’s
indices before invoking the kernel and may finish work for other callers after one exits. Cancellation and admission budgets
must account for already submitted work.

A resident accelerator pipeline needs transfer, synchronization, evidence and warm-up costs
measured on its deployment hardware, including throughput at the required f64 precision.
The M1 host had no supported f64 EXLA GPU client. The Apple Metal shading language omits
the double scalar type. No GPU timings were collected. [Metal Shading Language Specification, §2.1](https://developer.apple.com/metal/Metal-Shading-Language-Specification.pdf#page=25)

## Trajectory handle

`Orbital.Astro.Trajectory.handle/1` supplies
`{{1, header, cip, sun, days}, anchors, step, {tag, mu, zonal}}` to the private NIFs.
All five immutable binaries contain native-endian float64 rows. The header
contains first and last TT seconds, knot spacing and nine frame-bias entries.
When sub-daily terms are enabled, the header continues with their first TT epoch,
step in seconds and six-point interpolation knots of xp, yp (arcseconds) and UT1
(seconds). The native sampler adds the deltas after daily interpolation.
CIP knots contain X, Y and s. Sun rows contain UTC seconds and geocentric
position in km. Earth-orientation rows contain UTC seconds, TAI offset, UT1
relative to TAI, pole coordinates, celestial pole offsets and three stencil
flags. Anchor rows contain UTC seconds, inertial km and km/s. Epochs are
relative to J2000. Tag 0 uses a local RK4 step with coefficients from `Gravity.zonal_j2/3`.
Tag 1 sets both coefficients to zero and evaluates a Cartesian cubic from
the two bracketing rows. Limb holds include the following row for that bracket.

Construction checks finite fields, chronological tables and the maximum
anchor gap. A worker reuses the packed environment while the dataset is
unchanged. Each kernel borrows rows for the call, checks the layout and
reads only the brackets and stencils it needs. Unaligned binaries are
supported. Never construct handles from untrusted tuples or persist them.
A locally valid bracket cannot detect a disorder elsewhere in a forged grid.

Platform ABI 2 supplies `Native.states/2`. Each native-endian UTC input
produces 19 big-endian doubles in this order — inertial position, terrestrial
position, terrestrial unit Sun direction, UTC epoch and the row-major
inertial-to-terrestrial rotation. Illumination ABI 9 uses the same reader
directly in its search and interval screen.

## Reproducing the comparison

Build the release library with Cargo using a Rust toolchain compatible with the locked
Rustler dependency. The BEAM loader checks the module name and ABI before enabling native
calls. Build the library from the same revision as the worker before upgrading. The interval classifier keeps
its previous wire format. The 261-byte point result is byte-packed. A consumer needing
aligned f64 arrays must copy or transpose the fields.

Run these commands from the repository root. The scripts write the identical-input corpus
to the temporary directory. Each invocation starts a fresh VM.

```sh
packages/orbital_reflector/native/illumination/build
nif="$PWD/packages/orbital_reflector/native/illumination/target/release/liborbital_illumination"
corpus=$(mktemp -d)
(cd packages/orbital_mission_reference && MIX_ENV=prod mix run \
  ../orbital_bench/dev/benchmark_indexed_illumination.exs "$nif" "$corpus")
(cd packages/orbital_bench && mix run dev/benchmark_indexed_illumination_nx.exs "$corpus")
ORBITAL_TEST_ILLUMINATION_NIF="$nif" tools/test --jobs 1 --only-changed orbital_mission_reference -- \
  test/orbital/mission_reference/opportunity/illumination_batch_test.exs
(cd packages/orbital_reflector/native/illumination && cargo test --locked)
```

For the fine-scan comparison, run the timed driver with six spacecraft and `--duration-s 250`.
Run once with `--illumination-nif "$nif"` and once without it. For the full-day comparison,
use the certified-interiors workload in the [scaling report](refined_fleet_scaling.md#production-discovery-with-certified-interiors).
The `--elixir-points` option keeps the native interval certificates while evaluating surviving
points with Elixir. Keep the environment dataset's absolute path the same when comparing
complete evidence digests across worktrees. Each report records the verified file location.

## Search behavior and agreement

The certified full-day baseline yielded 16,901 active stack observations. Event accounting
and function calls accounted for 4,833. Evidence validation and assembly accounted for 2,271.
Together these accounted for 42.0%, before any packing or decoding costs. Environment
queries and rotations accounted for another 2,919 observations (17.3%). Packing or
decoding was the innermost classified frame in only 16 observations. Another 395
observations in the native wrapper could not be attributed more precisely. Native point
observations now retain numeric columns and masks in the cache. A guarded event function
projects its margin from the already evaluated prerequisite only when its callback identity
matches. Source queries, budget charges, midpoint and root ordering, and endpoint checks
retain their original semantics. A midpoint depends on the refined crossings in its cell.
The batched mission-evaluation function has no window condition, and every condition function
requires a checked prerequisite. None of these midpoint checks qualifies for independent
batching.

The 301-state trajectory yielded 601 indexed samples with and without a previous state.
On this host, Elixir and Rust matched on all 6,611 binary margin values and all 8,745
numeric evidence fields or vector components. A one-item call uses the same geometry as
the corresponding item in a batch. The tensor path uses explicit f64 constants. When a known
tensor margin falls within its column tolerance of zero, the benchmark replaces the entire
item with the reference result. All three adjacent/equal elevation-limit fixtures took this
path. The mixed-domain fixture also checks invalid current and prior rows alongside valid
duplicates. Hardware, compiler settings and the coordinate pipeline matter to these results.

The full-day before/after audit compared the ordered requests, opportunities, activities,
selection decisions and remaining budgets. It found 31 endpoint irradiances differing by
at most 5.43 × 10⁻²⁰ W/m². These values occur in the endpoint metrics, the check value and
margin, and the copy of that evidence in each selection decision. They explain the changes
in the decision, schedule-with-evidence and complete-plan digests. The ordered window
boundaries and physics digests matched. Both runs charged 28,002,460 evaluations, found
15,612 windows and proposed 2,582 bookings, with zero verified service. All five digests
matched in the fine scan, which charged 2,284,874 evaluations and scheduled two activities
from 98 windows.

## Measured costs

Measurements used an Apple M1 with eight cores and 16 GiB of memory, macOS 15.8, OTP 29,
Elixir 1.20.4, Rust 1.97.0 and EXLA 0.11.0 on CPU. Inputs repeat up to 256 distinct states
from the reference trajectory at one site. Warm timings are medians of nine calls in µs per
batch. Pack includes scene validation, coordinate conversion and construction of all three
native tables. Decode reads the native output into intermediate rows. The prepared Elixir
loop reads the same binary inputs. The dirty call includes native dispatch and result
allocation. API columns include work validation and construction of typed results. Full
evidence is requested for every work item in the last two columns.

| Items | Pack | Decode | Prepared Elixir | Dirty Rust | Elixir API | Rust API | Elixir + evidence | Rust + evidence |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 8.62 | 0.12 | 3.00 | 7.46 | 12.71 | 8.79 | 15.92 | 11.29 |
| 8 | 66.46 | 0.46 | 41.79 | 3.75 | 103.38 | 70.29 | 127.17 | 85.92 |
| 32 | 235.12 | 1.54 | 153.42 | 9.29 | 362.00 | 227.50 | 443.00 | 290.17 |
| 64 | 407.75 | 3.08 | 321.58 | 15.67 | 745.83 | 448.79 | 778.88 | 610.42 |
| 256 | 1,595.21 | 14.42 | 1,281.83 | 68.38 | 2,875.71 | 1,713.21 | 3,417.75 | 2,430.50 |
| 1024 | 1,962.21 | 77.00 | 5,017.50 | 252.79 | 6,930.29 | 2,071.67 | 8,736.21 | 4,952.08 |
| 4096 | 1,691.38 | 451.17 | 27,857.92 | 939.75 | 38,564.58 | 4,633.46 | 52,728.42 | 24,818.83 |

At 4,096 items, prepared point geometry was 29.6× faster in Rust.
The typed API speedup was 8.3× for margins and 2.1× with full evidence.
Native library load took 662.34 ms in this VM. The first dirty call took 19 µs.
For one prepared item the warm normal-scheduler call took 0.33 µs and the dirty
call took 7.46 µs. A full single-state model evaluation took 75.79 µs
with Rust and 64.00 µs with Elixir.

The cancellation experiment raced a message against one submitted dirty call and measured time
to the worker’s acknowledgement after return. Over 21 calls at each size, the observed median
and maximum were as follows. Runtime scheduling and load can extend these latencies.

| Items | 1 | 8 | 32 | 64 | 256 | 1024 | 4096 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Median (µs) | 8.96 | 6.88 | 9.96 | 17.08 | 65.75 | 248.04 | 941.42 |
| Maximum (µs) | 20.42 | 8.50 | 15.96 | 22.04 | 75.00 | 293.17 | 1,029.83 |

The fused EXLA CPU prototype emits status, masks and margin columns. It has no rich-evidence
wrapper. Resident and host-input calls both synchronize by reading the output, so the resident
column bounds the cost of arithmetic plus output transfer. The cold column includes JIT
compilation for that input shape. Host packing reads the same in-memory big-endian buffers,
and host classification includes threshold adjudication. Packing, decode and classification
are individual observations.

| Items | Tensor pack (µs) | Cold (ms) | Warm resident (µs) | Warm host (µs) | Decode (µs) | Classification (µs) |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 12464 | 271.22 | 71 | 625 | 0 | 20 |
| 8 | 652 | 132.85 | 91 | 620 | 2 | 14 |
| 32 | 412 | 147.88 | 95 | 619 | 6 | 73 |
| 64 | 573 | 148.25 | 103 | 617 | 13 | 112 |
| 256 | 420 | 161.92 | 109 | 723 | 51 | 578 |
| 1024 | 606 | 146.64 | 239 | 1038 | 608 | 1196 |
| 4096 | 1226 | 184.30 | 574 | 2168 | 2605 | 5096 |

## Fleet workload timings

The before/after rows use three alternated fresh VMs for each arm. Values are medians with
observed ranges in parentheses. A used six spacecraft, 2,000 sites, one day, 30-second
anchors and certified interiors. B used the same spacecraft and site counts for 250 seconds
with a fine scan. RSS is peak child memory. Wall time includes report assembly and the
benchmark summary.

| Workload and point backend | Discovery (s) | Wall (s) | RSS (MiB) |
| --- | ---: | ---: | ---: |
| A, Rust, before | 34.81 (33.26–38.36) | 60.02 (58.19–62.63) | 1357.10 (1309.80–1472.80) |
| A, Rust, after | 34.18 (33.03–36.64) | 58.80 (58.25–63.12) | 1438.20 (1325.20–1482.70) |
| B, Rust, before | 2.06 (2.01–2.10) | 3.43 (3.40–3.47) | 329.60 (328.70–337.80) |
| B, Rust, after | 1.67 (1.66–1.74) | 3.04 (3.04–3.11) | 339.30 (319.10–344.20) |
| B, Elixir, before | 2.11 (2.09–2.12) | 3.52 (3.46–3.54) | 330.60 (326.40–340.80) |
| B, Elixir, after | 2.11 (2.11–2.11) | 3.51 (3.47–3.52) | 335.80 (329.00–357.10) |
| A, direct | 33.31 (31.51–33.63) | 57.09 (56.23–57.95) | 1465.50 (1433.20–1469.60) |
| A, combined workers | 29.34 (28.02–29.73) | 53.24 (52.10–53.99) | 1490.60 (1445.70–1557.40) |

With the same native interval classifier and Elixir evaluating the surviving points, a
single A run took 36.22 s in discovery and 60.41 s overall.
All five digests matched between the current Elixir and Rust point backends. An ordered
field-by-field comparison found identical requests, opportunities, activities, selection
decisions and remaining budgets. A single 640-spacecraft,
2,000-site, 250-second run took 207.04 s in discovery and 236.22 s
overall, with 1247 MiB peak child RSS. It found 10,505 windows,
scheduled 100 activities and charged 253,684,048 evaluations.

The prepared Rust kernel speedup of 29.6× translated to median discovery reductions
of 2% in A and 19% in B. The full-day ranges overlap substantially.
An earlier set of alternating measurements found about 15% in both workloads. The clean
repeat supports a fine-scan improvement and leaves the full-day improvement uncertain.
At 4,096 items packing cost 1,691 µs and the
dirty kernel call cost 940 µs. The full one-state Rust model took 75.79 µs
and Elixir took 64.00 µs. An earlier nine-call median measured 60.29 µs and 54.38 µs,
respectively. That run measured a 34.7× prepared-kernel speedup at 4,096 items,
1,674 µs for packing and 951 µs for the dirty call. At that measurement the native scalar
carried an 11% penalty. Midpoints and
refinement accounted for about 39% of baseline worker observations. Keeping each search on a
single backend gives every scan and refinement the same threshold behavior. Bitwise CPU
agreement was measured on this host and math library. The API guarantees ordering, mask and
classification semantics and declares per-column tolerances.

Environment queries and rotations accounted for 17.3% of baseline worker observations.
Reusing the environment and orientation per epoch, as in the prepared orientation timeline
for pass geometry, and reducing input packing are the next opportunities to measure.
Default Elixir peak RSS on B moved from 330.6 to 335.8 MiB. The benchmark
does not attribute peak memory to individual allocations. An earlier comparison measured
335.5 and 349.1 MiB respectively. The final three-run ranges overlap.

With four workers, combining immediately available batches improved full-day median discovery
by 12% and wall time by 7% against direct dispatch. It combined 63–82 groups per run.
Keep it opt-in for comparable concurrent workloads. Unbatched calls use direct dispatch.

## Cartesian variational propagation

The numerical fleet adapter emits a supplemental big-endian binary64 buffer. Each sample holds
six row-major rows of initial-state and parameter derivatives. The work-item metadata gives the
column count, ordered selectors and derivative methods. Configuration and output budgets cover
failed items as well. See the [numerical propagation guide](../../../orbital_astro/docs/numerical_propagation.md)
for frames, units, continuation and dense interpolation.

On Apple M1, OTP 29 and Elixir 1.20.4, one scheduler, medians of seven warm calls per configuration,
a one-hour arc with 61 output epochs had the following wall times. RK4 used a fixed 10 s step.
DOP853 used the default tolerances. Each RK4 run evaluated 1,440 stages and each DOP853 run
evaluated 305 stages. Turning on derivatives evaluates the partials at those same stages.

| Forces | RK4 state / STM / STM+Cd (ms) | DOP853 state / STM / STM+Cd (ms) |
| --- | --- | --- |
| Two-body | 0.385 / 4.151 / — | 0.301 / 2.285 / — |
| J2 | 0.494 / 4.058 / — | 0.337 / 2.312 / — |
| J2 + exponential drag | 2.290 / 9.259 / 10.515 | 0.759 / 3.667 / 3.969 |

J2/DOP853 took 6.86× as long with the STM. Reductions rose from 12,412 to 129,526 and VM
GC-reclaimed words from 78,332 to 644,531. The serialized result grew from 22,385 to
42,582 bytes. These are distinct measures of execution work, transient heap traffic and
retained output size. The packed-fleet comparison used ten-minute J2 arcs with two
output samples per item. Scalar calls prepared each configuration independently.

| Items | Scalar (ms) | Term fleet (ms) | Packed fleet (ms) | Input encode / decode (µs) |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 0.512 | 0.515 | 0.517 | <1 / <1 |
| 64 | 27.58 | 25.38 | 25.79 | 15 / 18 |
| 1024 | 370.62 | 365.90 | 366.49 | 291 / 497 |

The backend microbenchmark evaluates one J2 augmented RHS per input, with six nonidentity
tangent columns. Its native-endian 42-double scratch buffers are local to the benchmark.
Elixir consumes prepared terms. Rustler consumes a packed binary on a dirty CPU scheduler.
EXLA CPU times include materializing the result as a binary. The cold column includes compilation
for the input shape. The 11-sample warm medians exclude initial compilation.

| Items | Pack (µs) | Elixir pre-sized (µs) | Rust (µs) | EXLA resident / host input (µs) | EXLA cold (ms) | Unpack floats (µs) |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1 | 1 | 4 | 51 / 97 | 174 | <1 |
| 64 | 106 | 101 | 8 | 54 / 116 | 45 | 56 |
| 1024 | 1418 | 1555 | 33 | 154 / 277 | 62 | 1156 |
| 4096 | 8506 | 6256 | 106 | 374 / 668 | 63 | 5021 |

Heap growth affected the Elixir timing at larger batch sizes. A fresh ordinary worker took
2,931 µs with eight collections for 1,024 items and 11,819 µs with 13 collections for
4,096. A fresh worker with a minimum heap of 1,200 words per item recorded zero collections
in both timed calls and took 4.02× as long for 4× the work. The table uses that controlled
measurement. Copying input terms to the isolated worker occurs before the timer. The
same calls in the long-lived benchmark process took 2,029 and 19,213 µs. Loading the
native library took 1.82 ms, and its first one-item call took 22 µs.

Maximum absolute component disagreements were 5.21e-18 for Rust and 6.94e-18 for EXLA.
Keep the Elixir integrator for composable forces. The native kernel pays off most when many
stages reuse resident buffers. A production backend decision needs a full integration with
high-degree gravity, adaptive divergence and real output retention. Reproduce the end-to-end
runs with `benchmark_composed_propagation.exs --variational` from `orbital_astro` and the
kernel runs with `dev/variational_rhs/build.sh` then `mix run dev/variational_rhs/compare.exs`
from `orbital_bench`.

### Static gravity field and Cartesian STM

Use the Elixir field by default. For high-degree propagation the caller can
select the field-only Rust CPU kernel. Orientation, other forces, adaptive
steps, checkpoints and output collection still run through the composable
propagator. With degree/order 70 and an STM, this reduced a one-day
integration from 1,715 ms to 252 ms (6.8×). EXLA CPU took 1,498 ms through
the same scalar stage interface.

These are warm medians on an Apple M1, Elixir 1.20.4, OTP 29.0.5, one BEAM
scheduler and Rust 1.93.1 in release mode. The field is static, fully
normalized and synthetic. The orbit starts at (6778.137, 100, 51) km and
(−0.3, 7.6, 0.81) km/s. DOP853 uses absolute tolerances of 1e-7 km and
1e-10 km/s and a relative tolerance of 1e-12. The returned states and STMs
are retained every 900 s. Integration timings include force preparation,
configuration binding, rotation, calls across the backend boundary and output.

| Field | RHS calls per day | Elixir state / STM (ms) | Rust state / STM (ms) |
|---|---:|---:|---:|
| Closed-form J2 | — | 4.36 / 30.1 | — |
| 20 × 20 | 6,551 | 64.2 / 162 | 10.6 / 43.1 |
| 70 × 70 | 8,373 | 753 / 1,715 | 73.1 / 252 |

For four independently stepped spacecraft with starting radii offset by
0, 150, 300 and 450 km, two hours and nine outputs per spacecraft, Elixir
took 487 ms, Rust 92.1 ms and EXLA 443 ms. The Elixir and Rust fleet results
each occupied 34,851 bytes in external term format, including checkpoints.
Over the day, EXLA's largest position difference from Elixir was 3.27 mm
and its largest relative STM Frobenius difference was 7.91e-10.
Both adaptive runs accepted 595 and rejected 86 steps. Their meshes differed
in rounding and step size (maximum accepted steps of 188.6969748 s in Elixir
and 188.6969092 s in EXLA). The small RHS differences propagate through
the trajectory and adaptive controller. Every retained Rust state and STM
was exactly equal to the Elixir value in both workloads.

#### Cost of a prepared terrestrial field

Both derivative orders use one normalized Cartesian solid-harmonic
recurrence. A row holds coefficient pairs for each output channel. In an
Elixir comparison against separate column walks per channel, fusing eight
channels reduced degree-20 acceleration plus Hessian from 41.9 to 19.4 µs
and degree-70 from 437 to 185 µs. The state-only preparation builds just
three channels. The STM path builds eight and recovers the final diagonal
entry from Laplace's equation.

| Degree and order | Elixir a / a + gradient (µs) | Rust a / a + gradient (µs) | State preparation and binding, Elixir / Rust (ms) |
|---:|---:|---:|---:|
| 2 | 0.53 / 1.29 | 0.14 / 0.26 | 0.040 / 0.038 |
| 8 | 2.15 / 5.18 | 0.26 / 0.56 | 0.139 / 0.163 |
| 20 | 8.64 / 19.7 | 0.78 / 1.83 | 0.556 / 0.662 |
| 70 | 87.5 / 183 | 7.02 / 16.6 | 6.83 / 6.95 |
| 120 | 256 / 569 | 19.7 / 45.9 | 22.1 / 25.2 |
| 180 | 592 / 1,666 | 50.9 / 108 | 60.9 / 56.5 |
| 360 | 5,112 / 5,945 | 182 / 410 | 302 / 355 |

At degree 70 the 2,556 retained coefficients cost about 34 ns each for
Elixir acceleration and 72 ns each with gradient (2.7 and 6.5 ns in Rust).
The preparation column times a one-state fleet call at its initial epoch and
includes binding and checkpoint generation. A uniform rotation matrix took
0.045 µs. A prepared nominal IERS timeline lookup including EME2000 bias
took 2.69 µs. Tesseral orientation is evaluated at every stage. Native calls
through field degree 120 use the normal scheduler with a checked degree bound.
Larger fields run on a dirty CPU scheduler.

The field timings include recurrence, allocation and process garbage
collection. At degree 360 the broad sweep times only two evaluations per
sample. In a second test with seven series of twenty evaluations and a
collection before each series, medians were 3.92 ms for acceleration and
6.66 ms with the Hessian. At the medians the VM recorded 27 and 60 garbage
collections per series. The short-sample ratio understates the cost of the
extra channels. Neither series isolates cache effects.

The J2 closed form took 0.19 µs per acceleration and 0.25 ms for an hour
with DOP853. The general degree-two, order-zero field with the same axis
and coefficients took 0.70 µs and 0.43 ms. The presets keep the closed form.

#### Reusing the field across configurations

`GravityField.prepare_field/2` builds an immutable set of derivative tables
and a digest of the retained coefficient values. Each subsequent configuration
binds its own orientation. Checkpoint identity includes the source, retained
content, constants, layout, backend and orientation. Changing a coefficient
in memory and preparing the field again invalidates an older checkpoint.

The first two columns below measure the former Elixir per-configuration
construction and the separate deterministic row hash. The last column
measures the entire first-sample fleet call with a prepared field, including
configuration binding, state or STM output and checkpoint. Each pair gives
state-only / STM timings in microseconds. Uniform orientation was used in all
rows.

| Degree | Build per configuration, before | Row hash, before | Complete call with prepared field |
|---:|---:|---:|---:|
| 2 | 8 / 43 | 10 / 11 | 16.4 / 19.6 |
| 8 | 118 / 384 | 17 / 18 | 16.2 / 20.1 |
| 20 | 602 / 1,808 | 62 / 63 | 16.2 / 19.1 |
| 70 | 7,166 / 20,718 | 743 / 743 | 16.2 / 19.7 |
| 120 | 19,385 / 61,645 | 2,359 / 2,393 | 16.0 / 19.9 |
| 180 | 49,866 / 141,424 | 5,537 / 5,463 | 16.1 / 19.6 |
| 360 | 296,088 / 779,999 | 27,431 / 25,070 | 16.0 / 21.4 |

At degree 70 the one-time build including the content digest took 6.81 ms
for state-only and 17.2 ms for STM. A 64-configuration fleet with distinct
orientations, one initial state and one retained STM per item took 1,114 ms
when each row rebuilt the field. Sharing the prepared field took 1.18 ms
for the same call, plus the one-time build.

#### Batched tangent RHS

Inputs contain a Cartesian state and six tangent columns per item. The
EXLA CPU experiment walks degrees across all orders and items, contracts the
prepared coefficients, and applies the resulting Hessian to the tangent
columns. Native timings include one field call per item and BEAM assembly
of the tangent RHS. All three paths use the same coefficients. The largest
absolute difference across augmented outputs was 1.31e-16. Warm EXLA
timings include extracting the output bytes. Term packing is timed separately.

| Items | Elixir (µs) | Rust (µs) | EXLA resident (µs) | EXLA with input transfer (µs) | Term packing (µs) | EXLA first call (ms) |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 285 | 18 | 140 | 174 | 1 | 121 |
| 64 | 11,616 | 1,119 | 1,448 | 1,481 | 72 | 73.5 |
| 1,024 | 193,440 | 18,028 | 15,442 | 17,082 | 2,732 | 83.5 |
| 4,096 | 835,267 | 72,874 | 84,380 | 82,238 | 8,468 | 165 |

At 1,024 resident items EXLA had the shortest kernel time. The production
choice follows the independently stepped orbit and fleet measurements.
The EXLA integration benchmark submits one augmented item per stage. There
is no synchronized multi-orbit adaptive EXLA integrator in this comparison.

Reproduce from the repository root with the pinned Elixir toolchain and a
release Rust build. The batch script uses the bench package's EXLA dependency.

```sh
(cd packages/orbital_astro && native/gravity_field/build)
(cd packages/orbital_astro && ERL_FLAGS="+S 1:1" mix run ../orbital_bench/dev/gravity_layout.exs)
(cd packages/orbital_astro && ERL_FLAGS="+S 1:1" mix run ../orbital_bench/dev/gravity_preparation.exs)
(cd packages/orbital_astro && ERL_FLAGS="+S 1:1" mix run ../orbital_bench/dev/gravity_field.exs)
(cd packages/orbital_bench && ERL_FLAGS="+S 1:1" mix run dev/gravity_batch.exs)
```
