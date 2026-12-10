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

## Illumination layout

The indexed interface accepts up to 4,096 work items, 8,192 states and 4,096 prepared sites.
Each work item contains three big-endian u32 indices for the current state, site and previous
state. The largest u32 denotes an absent previous state. The BEAM caller owns the immutable
inputs. The native function allocates its output binary and transfers ownership to the BEAM.

| Table | Big-endian fields in storage order |
| --- | --- |
| State | 16 f64 values. Terrestrial position (km), terrestrial unit Sun direction, epoch (s), nine row-major entries of the inertial-to-terrestrial rotation. |
| Site | 20 f64 values. Unit surface normal, terrestrial origin (km), occulting radius (km), tangent of solar angular radius, solar flux (W/m²), mirror area (m²), reflectivity, transmission, minimum elevation (deg), solar angular radius (deg), minimum irradiance (W/m²), maximum solar elevation (deg), maximum incidence (deg), maximum tracking rate (deg/s), mirror dimension (m), target radius (km). |
| Result | One status byte, two u16 masks (known and passing), 20 geometry/optics f64 values, tracking rate and 11 f64 margins. Geometry directions and normals in this result are inertial. Mask bit zero describes the first margin. A masked margin's payload is ignored. |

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
| 9 | Nominal minor diameter minus requested target diameter | km | 1e-9 |
| 10 | Nominal irradiance minus required irradiance | W/m² | 1e-12 |

Bits 1–10 use inclusive nonnegative comparisons when known. A missing or degenerate prior
normal makes the tracking guard and tracking margin unknown. A nonpositive ground projection
makes containment unknown. In shadow, the continuous irradiance margin is unknown and the
separate shadow margin describes the boundary. Geometry/domain errors zero both masks.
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
| 1 | 7.08 | 0.12 | 2.46 | 1.62 | 9.00 | 7.17 | 12.04 | 10.33 |
| 8 | 56.04 | 0.42 | 37.00 | 3.12 | 90.96 | 63.71 | 104.04 | 78.38 |
| 32 | 204.75 | 1.33 | 149.83 | 8.58 | 348.75 | 222.04 | 401.21 | 290.25 |
| 64 | 390.92 | 3.04 | 306.92 | 15.92 | 838.46 | 504.21 | 799.75 | 665.88 |
| 256 | 1,604.42 | 13.17 | 1,308.17 | 67.67 | 2,844.92 | 1,761.38 | 3,380.00 | 2,361.92 |
| 1024 | 1,918.17 | 75.29 | 5,070.29 | 251.08 | 6,717.42 | 2,142.83 | 8,840.04 | 4,984.08 |
| 4096 | 1,674.42 | 454.67 | 33,008.83 | 951.46 | 38,190.62 | 4,547.67 | 50,379.25 | 24,468.54 |

At 4,096 items, prepared point geometry was 34.7× faster in Rust.
The typed API speedup was 8.4× for margins and 2.1× with full evidence.
Native library load took 0.78 ms in this VM. The first dirty call took 39 µs.
For one prepared item the warm normal-scheduler call took 0.33 µs and the dirty
call took 1.62 µs. A full single-state model evaluation took 60.29 µs
with Rust and 54.38 µs with Elixir.

The cancellation experiment raced a message against one submitted dirty call and measured time
to the worker’s acknowledgement after return. Over 21 calls at each size, the observed median
and maximum were as follows. Runtime scheduling and load can extend these latencies.
| Items | 1 | 8 | 32 | 64 | 256 | 1024 | 4096 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Median (µs) | 6.88 | 6.00 | 9.42 | 16.67 | 66.21 | 247.00 | 934.12 |
| Maximum (µs) | 22.04 | 29.46 | 20.00 | 22.33 | 72.00 | 274.08 | 972.42 |

The fused EXLA CPU prototype emits status, masks and margin columns. It has no rich-evidence
wrapper. Resident and host-input calls both synchronize by reading the output, so the resident
column bounds the cost of arithmetic plus output transfer. The cold column includes JIT
compilation for that input shape. Host packing reads the same in-memory big-endian buffers,
and host classification includes threshold adjudication. Packing, decode and classification
are individual observations.

| Items | Tensor pack (µs) | Cold (ms) | Warm resident (µs) | Warm host (µs) | Decode (µs) | Classification (µs) |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 12679 | 254.15 | 115 | 609 | 0 | 7 |
| 8 | 646 | 144.38 | 89 | 606 | 2 | 15 |
| 32 | 426 | 147.19 | 89 | 608 | 6 | 74 |
| 64 | 669 | 150.72 | 103 | 620 | 13 | 118 |
| 256 | 461 | 150.14 | 131 | 699 | 55 | 826 |
| 1024 | 560 | 143.87 | 218 | 1046 | 669 | 1230 |
| 4096 | 1334 | 182.25 | 520 | 2149 | 2377 | 4935 |

## Fleet workload timings

The before/after rows use three alternated fresh VMs for each arm. Values are medians with
observed ranges in parentheses. A used six spacecraft, 2,000 sites, one day, 30-second
anchors and certified interiors. B used the same spacecraft and site counts for 250 seconds
with a fine scan. RSS is peak child memory. Wall time includes report assembly and the
benchmark summary.

| Workload and point backend | Discovery (s) | Wall (s) | RSS (MiB) |
| --- | ---: | ---: | ---: |
| A, Rust, before | 35.65 (30.53–39.62) | 60.39 (54.09–67.80) | 1482.10 (1374.70–1636.60) |
| A, Rust, after | 30.32 (29.70–32.26) | 54.32 (53.97–57.48) | 1400.30 (1383.30–1486.70) |
| B, Rust, before | 2.06 (2.04–3.52) | 3.44 (3.38–5.44) | 337.00 (326.40–351.40) |
| B, Rust, after | 1.76 (1.63–2.55) | 3.14 (3.00–3.97) | 324.10 (302.90–330.40) |
| B, Elixir, before | 2.08 (2.05–2.09) | 3.46 (3.41–3.49) | 335.50 (332.60–338.70) |
| B, Elixir, after | 2.06 (2.05–2.06) | 3.42 (3.41–3.44) | 349.10 (341.90–364.20) |
| A, direct | 33.31 (31.51–33.63) | 57.09 (56.23–57.95) | 1465.50 (1433.20–1469.60) |
| A, combined workers | 29.34 (28.02–29.73) | 53.24 (52.10–53.99) | 1490.60 (1445.70–1557.40) |

With the same native interval classifier and Elixir evaluating the surviving points, a
single A run took 35.83 s in discovery and 59.78 s overall.
The two point backends had 2 of 5 matching evidence digests. A single 640-spacecraft,
2,000-site, 250-second run took 170.46 s in discovery and 196.06 s
overall, with 1657 MiB peak child RSS. It found 10,505 windows,
scheduled 100 activities and charged 253,684,048 evaluations.

On this host, the bounded CPU kernel improved median native discovery and total wall time
in both end-to-end workloads. The three-run ranges overlap for before/after discovery. The
default Elixir fine scan stayed within the observed range after sharing the reference physics.
With four workers, combining immediately available batches improved full-day median discovery
by 12% and wall time by 7% against direct dispatch. It combined 63–82 groups per run.
Keep it opt-in for comparable concurrent workloads. Unbatched calls use direct dispatch.
