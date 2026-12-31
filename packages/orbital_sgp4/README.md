# Orbital SGP4

Propagate Earth-centered TLE and SGP4 OMM mean elements using Vallado's July 2020
SGP4/SDP4 implementation and evaluate mixed catalogs with packed OEM ephemerides. TLE and [GP catalogs](../orbital_orbit_data/README.md#gp-catalogs)
in KVN, XML or typed JSON supply `Orbital.OrbitData.Sgp4Elements`. Pass the
elements from an entry’s `{:sgp4, elements}` orbit to `Orbital.Sgp4.init/1`.
Building this package or the distribution requires Rust 1.86 or later and its platform linker. Mix builds the locked Rustler crate in
release mode on Linux and macOS.

```elixir
{:ok, record} = Orbital.OrbitData.Tle.decode(tle_text)
{:ok, model} = Orbital.Sgp4.init(record.elements)
{:ok, {r_km, v_km_s}} = Orbital.Sgp4.propagate(model, 90.0)
{:ok, state} = Orbital.Sgp4.state_at(model, epoch, frame: Orbital.Foundation.Frame.itrf(), policy: eop)
{:ok, tile} = Orbital.Sgp4.Batch.propagate([model], utc_epochs)
```

For standalone Rust, use the [host model](../../crates/orbital_sgp4_model/src/lib.rs)
with parsed mean elements. The [Cargo example](../../examples/sgp4_consumer/src/main.rs)
converts TLE units and checks two published states. See [build and verification
instructions](../../docs/rust.md#host-sgp4). Elixir retains UTC handling,
frame preparation and mixed catalog scheduling.

For standalone Rust 1.91, the [dated ephemeris](../../crates/orbital_sgp4_ephemeris/src/lib.rs)
takes epoch-free mean elements, a split UTC epoch and explicit validity bounds.
The [station example](../../examples/access_windows_consumer/README.md)
shares one Earth publication between the GCRF view and station rotation.

Raw output is in TEME of date. Supply Earth-orientation parameters or an IERS
timeline for transformations to GCRF or ITRF. The batch prepares one transform
per absolute UTC epoch and applies it to every object, including the velocity
term. Direct TEME to ITRF retains the Vallado frozen-pole convention.
Kinematic TEME to GCRF includes CIO tilt through ITRF. The TEME edge uses
GMST82 for orientation and ERA spin for velocity, omitting equinox precession
of about 7.09e-12 rad/s at J2000 (50 µm/s at 7000 km and 0.30 mm/s at 42164 km).
Dense GCRF batches with fixed parameters amortize nutation over a one-hour
CIP table when the number of grid points covers at least twice its knot count.
Sparse grids and single epochs evaluate the series directly.
The returned shape is {objects, epochs, 6}. The states binary contains
little-endian float64 x, y, z, vx, vy, vz with epoch varying fastest within each
object. The companion status binary contains one byte per state in the same
order. The native kernel processes at most 32,768 samples and 16,384 resonance
integration steps per dirty-scheduler call. Larger public tiles are reassembled
in order. Size object tiles for the caller's memory budget at 49 bytes per sample.

The default gravity model is WGS-72 with improved operational mode, as in the
published verification output. Options are `:gravity` (`:wgs72`, `:wgs72old`,
`:wgs84`) and `:mode` (`:improved`, `:afspc`). The AFSPC node wrap matters for
low-inclination deep-space orbits. CelesTrak recommends AFSPC and WGS-72 for
JSPOC compatibility. [CelesTrak FAQ](https://celestrak.org/publications/AIAA/2006-6753/faq.php)

Initialization combines the UTC Julian day and its fraction before subtracting
2433281.5, reproducing the reference decoder's rounding. Scalar and batch propagation
subtract the whole seconds and femtosecond fractions before converting the
interval to minutes. The native V2 batch interface receives both integers for
each model epoch and each absolute grid query. UTC days have
86,400 coordinate seconds. The ±2,000,000-minute range bounds resonant
integration to 2778 steps and keeps the 720-minute increments exactly representable.
The range bounds computation. Prediction accuracy depends on element quality and age.

Scalar errors carry the failing offset and reason. Batch status 0 means success.
The Vallado codes are 1 (mean eccentricity), 2 (mean motion), 3 (perturbed
eccentricity), 4 (semilatus rectum) and 6 (decay). Code 5 is reserved. Status
254 indicates a non-finite computed state and 255 an out-of-range time.
Every failed slot contains six quiet NaNs, including decay. A model retains its
epoch sample code in `epoch_status` and can still propagate at other offsets. Prepared models
are immutable VM-local resources and can be shared between BEAM processes.

The registry name is `sgp4`. Use `Orbital.Sgp4.scenario/4` for a programmatic
scenario. An ordinary study manifest with `"propagator": "sgp4"` accepts a
two- or three-line string in the scenario's `tle` field. It derives the starting
Cartesian state from those elements. Maneuvers are unsupported.

## Comparing linked providers

`Orbital.Sgp4.Disagreement.compare(links, left_id, right_id, epoch, opts)`
compares distinct linked primary IDs inside the [identity overlay](../orbital_orbit_data/README.md#cross-provider-identity-links)
window. It includes unsafe groups for inspection and returns their safety reasons.
All deltas are right minus left. Source epoch kinds distinguish GP elements, OEM
creation and Cartesian state time. Metadata differences use only retained fields.

The default frame is TEME. GCRF and Earth inertial J2000 are also accepted.
Pass `frame:` and `policy:` as for `Batch.grid/2`.
The result reports position and velocity vectors and norms in km and km/s.
RTN projects those same differences onto the left state's radial, transverse
and normal axes without a rotating-frame derivative term. Missing coverage and propagation failures remain visible.
A Cartesian state is usable only at its own instant in its own frame.

Only supplied, simultaneous covariance matrices with matching common frame labels
yield a signed position-block difference and both traces in km². Object-local
frames have different axes even when labels match. Inspect the frame and time
offsets for unavailable comparisons. There is no covariance transport or assumption
of independent provider errors.

## Propagating a packed catalog

Prepare one grid for all tiles. Pass the element block from
`Catalog.elements/1` to read the published elements directly in Rust.
Use the same grid with `Batch.propagate(models, grid)` when reusing
initialized models across many sparse queries.

```elixir
alias Orbital.OrbitData.Catalog
alias Orbital.Sgp4.Batch

block = Catalog.elements(snapshot)
{:ok, grid} = Batch.grid(utc_epochs, catalog: block, frame: Orbital.Foundation.Frame.gcrf(), policy: eop)
n = Catalog.size(snapshot)
tile = 200

0..(n - 1)//tile
|> Stream.map(fn first ->
  rows = first..min(first + tile - 1, n - 1)
  {rows, Catalog.Elements.slice(block, rows)}
end)
|> Task.async_stream(fn {rows, view} ->
  {:ok, result} = Batch.propagate_catalog(view, 0..(Range.size(rows) - 1), grid)
  {rows, result}
end, timeout: :infinity)
|> Enum.each(fn {:ok, {rows, result}} -> consume.(rows, result) end)
```

Ranges are inclusive, zero-based and contiguous. Each output row corresponds
to the same position in `Catalog.ids(snapshot)`. The catalog path initializes
each row inside the native tile. It defaults to WGS-72 improved mode.
Pass the same options as scalar initialization in the fourth argument,
for example `Batch.propagate_catalog(block, rows, grid, gravity: :wgs84, mode: :afspc)`.
For OEM rows, pass the block to `grid/2` so each source frame gets a reusable
rotation and the UTC grid gets a split TAI index. Missing source transforms
return `:missing_ephemeris_grid`. The native kernel reads packed OEM batches
directly, interpolates in source axes and applies the velocity rotation term.
See [coverage and interpolation rules](../orbital_orbit_data/README.md#oem-catalog-entries).
The element-only path needs no OEM grid preparation.

| Status | Meaning |
| --- | --- |
| 0 | usable state |
| 250 | outside OEM coverage or in a gap |
| 251 | invalid OEM interpolation or non-finite transformed state |
| 252 | Cartesian state without a propagation model or an OEM placeholder stripped of its descriptor |
| 253 | invalid mean elements |
| 254 | non-finite initialization or propagation |

Failed samples occupy their slots with six quiet NaNs. Preserve the optional
`breaks` map when passing a tile to close-approach screening or avoidance.
It maps zero-based tile rows to ordered `{left_index, complete?, pieces}`
records. Each record replaces one interval of the dense tile. A piece is
`{u0, {p0, v0}, u1, {p1, v1}}` with fractions of elapsed TAI time and
three-component position and velocity tuples in the target frame (km, km/s).
Only increasing adjacent pairs produce records. Ordinary intervals within
one segment use the dense samples directly.

Each piece covers the positive-length intersection of the step and one
segment's usable span. At a shared endpoint the dense sample belongs to
the later segment. The preceding piece ends with the earlier segment's
limiting state, even when the maneuver falls between grid samples.
Screening restricts the primary cubic to each piece and builds a separate
object cubic from that piece's endpoint states. No cubic spans a maneuver
or gap. Choose a step that resolves the motion within each segment.
Use strictly increasing epochs and elapsed physical seconds for screening.

A shared endpoint alone does not cause a coverage gap. The kernel checks
continuity in split TAI before rounding fractions. A false `complete?` marks
unscreened time even if the rounded fractions meet. Gaps, failed samples
and pieces too short to represent leave the object in `coverage_gaps`.
Covered pieces next to gaps are still screened. A hit takes precedence
over `:coverage_gap`, and only full coverage without a hit yields `:clear`.
At a shared endpoint covariance lookup always selects the later segment,
including for a hit on the earlier piece.

Consume each tile promptly
to bound memory. A full 500,000 by 1,440 result would occupy 35.28 GB.

The [catalog benchmark](dev/catalog_bench.exs) uses synthetic identifiers,
a common UTC epoch and a mix of near-Earth and deep-space verification
shapes. On arm64 with OTP 29 and two schedulers, median GCRF wall times
after warm-up were as follows. Both paths start from an ingested snapshot
and check all statuses. The former path initialized every model and prepared
rotations per tile. The packed path shares the grid.

| Objects × epochs | Tile rows | Former | Packed | Packed states/s | Peak RSS, former → packed |
| --- | ---: | ---: | ---: | ---: | ---: |
| 30,000 × 1,440 | 200 | 7.870 s | 6.923 s | 6.24 M | 313 → 206 MB |
| 500,000 × 1 | 10,000 | 1.895 s | 0.202 s | 2.47 M | 2,861 → 595 MB |

Peak RSS includes the VM, feed generation and ingestion. At the time of that measurement, prepared native
models alone occupied 792 bytes each (23.76 and 396 MB respectively).
Run `ERL_FLAGS='+S 2' /usr/bin/time -l mix run dev/catalog_bench.exs 30000`
or substitute `500000` for the sparse case.

### Mixed catalog measurements

On arm64, OTP 29, two schedulers, median of five warm runs, GCRF grid and
200-row tiles, the [mixed benchmark](dev/oem_bench.exs) used 1,000 OEM
objects with three days of 60 s samples, half Hermite 7 and half Lagrange 7.
Each of the 1,440 queries was halfway between nodes. The mixed workload
adds the 30,000 GP objects above. Timings include grid preparation, slicing,
worker dispatch and status checks. Peak RSS also includes ingestion.

| Rows | Wall time | States/s | Peak RSS |
| --- | ---: | ---: | ---: |
| OEM only | 0.236 s | 6.11 M | 697 MB |
| GP and OEM | 7.129 s | 6.26 M | 711 MB |

OEM ingestion averaged 18.85 ms per member. Slicing all mixed views took
0.72 ms. Dispatching them to empty workers took 2.41 ms versus 256 ms
for passing the entire view to every worker. The scalar Elixir evaluator
measured 204,000 Hermite 7 and 97,900 Lagrange 7 states/s on one process.
Run `ERL_FLAGS='+S 2' /usr/bin/time -l mix run dev/oem_bench.exs mixed`
or substitute `oem`. The `maneuver` variant uses TEME segments of about
six hours each with alternating on-grid and off-grid boundaries and
reports the size and dispatch cost of the additional data. Run `mix run dev/oem_scalar.exs` for scalar timings.

## Reference and verification

Vallado, Crawford, Hujsak and Kelso describe the near-Earth and deep-space
branches, resonances, and published verification cases. The Rust kernel adapts the Vallado translation from sidereon-core 4.3.0
and preserves the operation order of the reference distribution. Both MIT
licence notices accompany the [port](../../crates/orbital_sgp4_model/src/vallado.rs)
in [the host crate](../../crates/orbital_sgp4_model/) and the
[Mix adapter](native/sgp4/). Include both notices when redistributing the code. CelesTrak permits commercial and personal use.
[Paper and verification suite](https://celestrak.org/publications/AIAA/2006-6753/)
· [Source terms](https://celestrak.org/publications/AIAA/2006-6753/faq.php)

The pinned distribution is python-sgp4 2.25. SHA-256 values are
`2ee7ad0e8f201e8251894083fe21e33a7aace2f43c871bf04357eb44a891b06e` (SGP4.cpp),
`2a5ec44e059a52b3173d78d9a28bda8142b4f6497c1eb16febc2cea4b5006b0c` (SGP4.h)
and `687bf28dbe52df86e8e60ab5cb4a08d1aa3dbcaf4e63b1f7ab95f044fbe3833b`
(tcppver.out). All 33 TLE blocks are checked by position in the file, including
the repeated catalog ID, the stale row where the epoch sample fails and the seven
first failing offsets. The 3.5-year high-eccentricity arc needs 2e-7 km per
position component. The other published bounds are 1e-8 km and 1e-9 km/s.

Run `tools/test orbital_sgp4 --jobs 1` from the workspace root. To regenerate the
parity fixtures, install python-sgp4 2.25 from source with CFLAGS and CXXFLAGS
set to `-O2 -ffp-contract=off`, then run `python dev/parity.py` and `python dev/omm.py`.
For all four mode/gravity grids use `python dev/parity.py --full /tmp/sgp4-full.json`
and set `SGP4_PARITY_FIXTURE=/tmp/sgp4-full.json` for the tests. The Python
wrapper executes the pinned reference implementation. Its full-precision outputs test interface and
compiler parity. The microsecond-epoch deep-space OMM agrees with the Python
OMM initializer within 5.3e-8 km and 4.8e-12 km/s at the three sampled epochs.

`python dev/frames.py` regenerates the independent PyERFA 2.0.1.5 frame
fixture from printed TEME vectors. It applies GMST82, polar motion, the CIO
chain, and the LOD-adjusted velocity rotation. Observed component differences
on macOS arm64 reached 5.2e-9 km and 5.3e-10 km/s. The test bounds of 2e-8 km
and 2e-9 km/s allow for rotation of the three rounded printed components
and platform math-library differences.

The catalog benchmark and Python comparator live in
[orbital_bench](../orbital_bench/dev/benchmark_sgp4.exs). The benchmark script
runs from this package, with one output frame argument (TEME, GCRF or ITRF).
