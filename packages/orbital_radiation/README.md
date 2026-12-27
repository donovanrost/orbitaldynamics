# orbital_radiation

Use `Orbital.Radiation.TrappedFlux` for omnidirectional trapped-particle spectra,
`Spectrum` for coverage and fluence, and `Regions` for entry, exit and peak flux.
Mix builds the Rust kernel with Cargo. The library has no network or filesystem
dependency at runtime.

## Inputs

Download the original files from the [NASA CCMC ModelWeb archive](https://git.smce.nasa.gov/ccmc-share/modelwebarchive/-/tree/main).
Preserve spaces, padding and line endings. Supply one map from
`RADBELT/fortran_code/` and its corresponding field file. Preparation verifies
both byte strings against the SHA-256 pins in [TrappedFlux](lib/orbital/radiation/trapped_flux.ex).
The prepared handle can be reused by multiple processes.

| Model | Map | Field file |
| --- | --- | --- |
| `:ae8min` | ae8min.asc | Jensen-Cain-Model-Coefficients/jensen_cain_62.dat |
| `:ae8max` | ae8max.asc | Jensen-Cain-Model-Coefficients/jensen_cain_62.dat |
| `:ap8min` | ap8min.asc | Jensen-Cain-Model-Coefficients/jensen_cain_62.dat |
| `:ap8max` | ap8max.asc | GSFC-Model-Coefficients/gsfc66.dat |

AE8 models electrons and AP8 models protons. Select solar minimum or maximum
explicitly. These are the full NSSDC PT-11B ASCII maps (March 1996 distribution,
including the AP8MIN line correction). See Vette (1991), *The AE-8 Trapped
Electron Model Environment*, NSSDC 91-24, and Sawyer & Vette (1976), *AP-8
Trapped Proton Environment for Solar Maximum and Solar Minimum*, NSSDC 76-06.

## Historical field convention

**The field and magnetic coordinates are specific to IRBEM-compatible AE8/AP8
analysis.** Time determines the rotation into ITRF. The magnetic epoch stays
fixed. These maps cannot track the present-day westward drift of the South
Atlantic Anomaly or resolve storms, anisotropy or pitch angle.

The archive's solar-phase labels 1964 and 1970 do not select IGRF epochs.
Following [ECSS table 9-1](https://www.spenvis.oma.be/ecss/e_st_10_04c/ecss_09_04_00.htm)
and [IRBEM](https://prbem.github.io/IRBEM/api/radiation_models.html), use
Jensen & Cain 1960 through degree 6 (1962, JGR 67, 3568) for both AE8 phases
and AP8MIN. AP8MAX uses GSFC 12/66 through degree 10 evaluated at 1970 with
linear and quadratic terms (Cain et al., 1967, J. Geomag. Geoelectr. 19, 335).

Two choices matter near a threshold. Measurements below cover 200 positions
per field from 1.02 to 7 Earth radii and 12 AP8MIN crossings at 10 MeV.

- [IRBEM get_intfield](https://github.com/PRBEM/IRBEM/blob/b334492/source/internal_field.f)
  uses WGS84 **geodetic latitude with geocentric radius** even for Cartesian GEO
  input. The header credits Stassinopoulos and Mead. This convention may predate
  IRBEM, but its use in deriving the original maps is unverified. Switching to
  geometric spherical angles changes relative vector error by about 0.19%,
  0.61%, 0.73% (median, p95, maximum), and relative L by about 0.00021,
  0.0013, 0.0023. At the crossings the median and maximum absolute changes
  in log10 flux were 0.012 and 0.057.
- Follow the field with RK4 at a step of one fiftieth of the local dipole
  shell radius. Integrate sqrt(1 − B/Bmirror) along the bounce path, using
  the near-equator quadratic minimum and the Hilton approximation for L.
  Use the degree-one moment for L and B0 = 31165.3 nT / L³ for the map ratio.
  One Earth radius is 6371.2 km. Conjugate mirrors beneath the surface retain
  positive L. The trace is bounded to 1000 steps. Compared with 400 steps per
  shell radius, the chosen quadrature shifted L by up to 0.000983 relative
  (200 versus 400 changed it by less than 0.000084). Median and maximum
  crossing shifts in log10 flux were 0.021 and 0.051. This discretization
  intentionally matches IRBEM. Using 31165.3 for the moment as well changed
  L by up to 0.31% and AP8MAX log10 flux at 10 MeV by up to 0.514 on shared
  positive samples.

## Spectra and intervals

```elixir
alias Orbital.Radiation.{TrappedFlux, Spectrum, Regions}
model = TrappedFlux.prepare!(:ap8min, map_bytes, field_bytes)
s = TrappedFlux.sample(model, trajectory, [1, 10, 20], earth_orientation: timeline)
Spectrum.coordinates(s, 0)
Spectrum.cell(s, 0, 1)
Spectrum.fluence(s)
```

Pass a sampled Foundation trajectory to use its anchors. For resampling supply
`step_s` with a trajectory or an EventSearch.Source. Sampling includes both
endpoints and uses the source's interpolation. Supply an Earth orientation
timeline or frame transform policy for inertial states. ITRF states need none.
For GCRF and EME2000, `earth_orientation:` also accepts `:nominal`, fixed
parameters or a daily series. These sources build [anchored orientation
tables](../orbital_astro/README.md#packed-positions-and-rotations) for
bounded chunks, including single-query event refinements. Sampling splits
spans longer than 31 days before building a table. Reuse a prepared timeline
to avoid repeated setup. For direct scalar series evaluation with fixed
parameters use `{:iers, parameters, :exact}`. Other frames continue through
the scalar frame graph.

`flux/3` accepts ITRF positions in km. `lookup/3` takes **{L, B/B0}** pairs
and bypasses both historical field choices. Its unused vector, B and minimum
columns contain zeros. `magnetic_coordinates/2` skips the energy calculation.
Batches are limited to one million positions and ten million cells.
Above 4096 samples the caller reads the source in order and up to six workers
transform and evaluate separate chunks using the shared native model. The
returned arrays retain the original order. Integration traverses the packed
rows once.

Use strictly increasing energies in MeV within the stored grid (AE8 0.04 to
6.99984375, AP8 0.1 to 400). NASA TRARA truncates scaled L and B/B0 − 1
to integers, clamps ratios below one, interpolates between equal-slope points
on adjacent L strings, then interpolates log10 flux in energy. The upper
missing-plane rule limits extrapolation from the preceding two planes.
We use the map domain. IRBEM's wrapper excludes additional inputs such as
AE8 below 0.05 MeV or around L ≤ 1.2 and AP8 above 300 MeV.

The packed little-endian float64 arrays are row-major, one row per epoch.
Integral flux above E is in cm⁻² s⁻¹. Subtract two valid integral cells for a
band. Differential flux in cm⁻² s⁻¹ MeV⁻¹ uses the decreasing secant at
E ± 0.001 MeV, clipped at the grid limits. Cells flag clipped and negative
(nonmonotonic) secants. A missing integral at E makes both statuses below-map. A missing endpoint
with a valid integral at E is distinct from a valid zero slope.
Inspect `integral_status` and `differential_status` for each cell.
`:below_map`, `:missing_endpoint`, `:outside_l_range` and `:trace_failed`
contribute zero without asserting physical absence. Fluence uses nonuniform
trapezoidal weights for both spectra and seconds per coverage status. Means
divide by the entire interval. Check coverage before using an integral for dose.

## High-flux windows

For GCRF and EME2000 searches, pass `:nominal`, fixed parameters or a daily
series directly. The search shares one Earth-orientation timeline across the
scan, boundary refinement and peak estimates. When the estimated table has
more knots than grid samples, the search uses bounded batches instead.
You can also supply a prepared timeline to share across searches.

For the one-day GCRF AP8MIN search in `dev/benchmark.exs` (10 s cadence,
10 MeV, threshold 130), three warm runs on an M1 Pro gave medians of
0.585 s with fixed parameters, 0.582 s with a supplied timeline and 0.597 s
with a daily series at a covered epoch. Each search made 14,733 event
function evaluations and found six windows.

```elixir
q = Regions.quantity(model, :integral, energy_mev: 10, earth_orientation: eop)
{:ok, result} = Regions.crossings(source, q, 130,
  starts_at: source.start, ends_at: source.stop, max_check_step_s: 10,
  time_tolerance_s: 0.05, max_iterations: 48, max_evaluations: 100_000)
```

The condition is flux ≥ threshold. The catalog builder
`Orbital.Events.EventDetectors.Thresholds.environment/4` also accepts
`:differential`, `:b_nt` and `:l` quantities built by `Regions.quantity/3`.
Compose signed conditions with `EventSearch.Function.combine/4` for B/L boxes.
To detect outer-belt crossings use an AE8 model and an electron energy.

Read each window's `entry`, `exit` and `peak`. A boundary can be `:clipped`
or `:unknown`. Inspect `uncovered_intervals` for gaps including unmodelled L.
Below-map cells use the zero contribution convention. Search brackets bound
sign transitions, including jumps. They do not imply a continuous root or
physical timing accuracy. The peak is a local refinement of the largest
observed sample including clipped ends. Cadence can hide short excursions
and higher peaks. Test sensitivity to cadence before interpreting a window.

## Total ionizing dose

`Orbital.Radiation.Dose` implements Seltzer's [SHIELDOSE-2 v2.10,
NISTIR 5477](https://nvlpubs.nist.gov/nistpubs/Legacy/IR/nistir5477.pdf)
(Appendices A and B, centre conversion in Appendix C). It estimates absorbed
dose in small detectors behind homogeneous aluminum. Use it for screening.
The idealized geometries omit actual structures, directional flux and
material stacks. It does not model displacement damage or single-event effects.

### Dose databases

Supply the original bytes of [protbas2.dat](https://raw.githubusercontent.com/zht13003/SHIELDOSE-2/24bca48a11cca9d0765de91e3bd2a214d5c72032/TotalDose/ConsoleApplication1/protbas2.dat)
and [elbrbas2.dat](https://raw.githubusercontent.com/zht13003/SHIELDOSE-2/24bca48a11cca9d0765de91e3bd2a214d5c72032/TotalDose/ConsoleApplication1/elbrbas2.dat)
from this third-party mirror. Keep the line endings. [NIST's licensing
statement](https://www.nist.gov/open/license) says employee works are
generally outside US copyright protection and foreign rights may apply.
Redistribution rights for these mirrored tables are uncertain. The package
ships neither database. `Dose.tables!/2` checks these SHA-256 digests.

| File | SHA-256 |
| --- | --- |
| protbas2.dat | `22b2f20bc73c8cdde083c351ea7f93ad9e52042546c4c5dda5c348411ca3cf8c` |
| elbrbas2.dat | `ff618dfadd5a6a368e289d3be4b0f21c3e4cf2e32b27baf7f5769036819320bd` |

The numeric cross-check against IRBEM b334492 matched 32,811 of 32,909
proton words. The 98 zero endpoints are placeholders. Following Appendix B
p. B-2, continue the last log slope without rounding. The reference stores
four significant digits there. All 31,617 electron and photon words match
after accounting for the extra synthetic endpoints in the reference and
its June 2013 correction. We reverse the bremsstrahlung detector-ratio
geometry slots for detectors 2 through 11. This corrects the published
read order. Aluminum already has the unity semi-infinite ratio in the
first slot. The other detectors have the reduced finite-slab photon
response in that slot. Electron slots are unchanged.

### Prepare and fold

```elixir
alias Orbital.Radiation.{Dose, Mission, Spectrum}

tables = Dose.tables!(proton_bytes, electron_bytes)
depths = for i <- 0..70, do: 0.05 * 400 ** (i / 70)
response = Dose.prepare!(tables, detector: :silicon, nuclear: :none,
  depths: depths, depth_unit: :mm_al)

solar = %{label: :solar, species: :proton, energies_mev: [1, 10, 100, 400],
          differential_fluence: [1.0e8, 2.0e7, 1.0e5, 1.0e2]}
curve = Dose.fold(response, [%{label: :trapped, fluence: Spectrum.fluence(s)}, solar])
Enum.zip(curve.depths_mm_al, curve.dose_rad.solid_sphere.total)
```

Share tables and prepared responses across processes. Select one detector
from `:aluminum`, `:graphite`, `:silicon`, `:air`, `:bone`, `:caf2`, `:gaas`,
`:lif`, `:sio2`, `:tissue`, `:water`. Nuclear interactions default to
`:none`. The approximate `:attenuation` and `:attenuation_neutron` options
add local secondary deposition and, for the latter, distributed neutron
dose. Seltzer discusses the limitations for hard spectra on p. 7.

Use 3–1000 strictly increasing positive depths in `:mm_al` or `:g_cm2`
(0.27 g/cm² per mm), at most 50 g/cm². Results return both depth grids.
Each geometry has `:electron`, `:bremsstrahlung`, `:proton` and `:total`
arrays in **rad of the detector material** (100 rad = 1 Gy). Inspect
`curve.sources` for each contribution and its provenance. Prepared responses, sources,
folds and missions have a string-keyed `provenance` map with a canonical
SHA-256 `"ref"`. The response includes its depth and energy grids and table
pins. Each source binds its fluence digest to the response and label. The
fold and mission cite their inputs in order.

- `:semi_infinite` gives the dose at depth in aluminum, `:finite_slab`
  the dose at the exit face. Both use the one-sided current of an isotropic
  field, one quarter of the omnidirectional fluence. Proton values coincide.
- `:solid_sphere` is the centre dose for full 4π irradiation, **twice**
  SHIELDOSE-2's third column. Each component uses twice the semi-infinite
  dose times (1 − its log slope against depth). The natural spline uses
  only the positive prefix on your grid. Two positive points use their
  secant, one uses a flat slope, none gives zero. Check `sphere_flags` for
  fallbacks and negative spline artifacts. Refine the grid when the
  slope is sensitive to spacing. The reference accepts at most 71 depths.

External sources use `:electron` or `:proton`, increasing positive energies
in MeV and time-integrated omnidirectional differential fluence in
cm⁻² MeV⁻¹. Supply at least two adjacent positive values or an all-zero
spectrum. Leading and trailing zeros trim support. External interior zeros
raise. For map fluences, negative integrated bins are clipped to zero
and listed in `clipped_mev`. Interior gaps split the log splines. A lone
positive map sample cannot define a spline. It contributes zero and is
reported in `isolated_mev` and `isolated_count`. Intervals
touching those zeros are omitted. `dropped_gap_fraction` estimates their
share, including isolated samples, by linear trapezoids within the trimmed
support. A lone positive bin with no other support counts as fully dropped.
Read `source.provenance["map"]["coverage_s"]` for the sampled differential
coverage in seconds by status, in energy order.

The optional `electron_grid` and `proton_grid` each take
`{minimum_mev, maximum_mev, count}`. Defaults are `{0.04, 6.99984375, 1001}`
and `{0.1, 400.0, 1001}`. Use 3–4097 points, within 0.005–50 MeV for
electrons and 0.01–10,000 MeV for protons. Nonzero support outside the
chosen grid raises unless you pass `truncate: true` to the fold. The
log-log spectrum spline is integrated by Simpson quadrature in log energy.
Each support window snaps to the nearest grid points, potentially half a
step beyond a supplied endpoint. Check `windows_mev` and refine the grid if
a positive interval collapses to one point.

### Multiple phases

```elixir
transfer = %{label: :transfer, source: transfer_source, step_s: 30,
             electron: ae8, proton: ap8, earth_orientation: timeline}
operations = %{transfer | label: :operations, source: operational_day}
mission = Mission.dose(response, [transfer, Map.put(operations, :duration_s, 365 * 86400)],
  external: [solar])
mission.dose_rad.solid_sphere.total
```

Use a bounded Source with `step_s` or a trajectory with optional resampling.
Choose prepared AE8 and AP8 models per phase. `Mission.fluence/1` returns
the pair of unscaled fluences. Sampling shares transforms and identical
fields and integrates in bounded chunks without retaining packed spectra.
The one-million-sample Source limit still applies. Split longer runs at a
shared endpoint. Phase coverage refers to sampled seconds. `duration_s`
scales the sampled mean to a representative duration. Check that the
sample captures the orbit's variability. Phases add independently, without
bridging gaps or checking overlaps. External sources contribute once.
Each source gets its own spline and sphere conversion before addition,
since these operations depend on spectral shape.

Override `electron_mev` or `proton_mev` to assess energy sensitivity. The
defaults divide each map interval into four equal parts, with 16 parts
per proton interval above 100 MeV (69 electron and 101 proton points).
On the [70 reference depths](https://prbem.github.io/IRBEM/api/radiation_models.html),
using only map nodes changed silicon total dose by up to 13%. Four equal
parts throughout still changed deep LEO sphere dose by 1.53% relative to
fourfold refinement. With the denser proton tail, maximum differences
against fourfold refinement were 0.751% in LEO, 0.285% in transfer and
0.368% in GEO across all geometries and both model pairings (AE8MAX with
AP8MIN and AE8MIN with AP8MAX). These are sensitivity checks at 60 s
cadence. Check energy spacing and cadence for your application.

## Verification

From the repository root run `tools/test --jobs 1 --only-changed orbital_radiation`.
Set `RADIATION_DATA` to one directory containing all six basenames and append
`-- --include integration` for the optional oracle comparisons. From this
package run `mix run dev/benchmark.exs` with that variable set for timings.

The sparse reference outputs in test/fixtures use SpacePy 0.8.0's IRBEM
b334492. The model .ref columns are B/B0, L, energy index, integral and
differential from get_AE8_AP8_flux. The .vec rows contain GEO xyz in Earth
radii, field xyz in nT, signed L and minimum B from get_intfield and
calcul_Lstar_opt. Orbit rows use fly_in_nasa_aeap1 with GEO Cartesian input,
two energies per model in table order, every 600 s in LEO and 360 s in GTO.
The orbit generator and grids are in the tests. No external library runs in CI.

Set `SHIELDOSE_DATA` to the directory containing both dose databases for
the tagged dose tests. Set both data variables for mission comparisons
and `mix run dev/dose_benchmark.exs`. The sparse `dose.ref` rows give
detector, nuclear option, zero-based depth index and three geometries
(semi-infinite, finite, full sphere) for each of electron, bremsstrahlung
and proton. These are IRBEM b334492 outputs on the test's 12 mm-grid
depths, with 60 log-spaced input points per spectrum, unit duration and
1001 integration points. The mission checks use the same oracle on
integrated map spectra.

On an M1 Pro with OTP 29 and Elixir 1.20.4, the median of three warmed
paired silicon dose runs from GCRF took 3.44 s with batching and 6.17 s
with exact scalar rotations. The 365-day LEO source has 525601 endpoints
at 60 s, zero fixed EOP, AE8MAX and AP8MIN, six workers and 71 depths.
The baseline passed bare fixed parameters to the scalar frame graph, which
evaluated the exact CIP series at every epoch. The largest Euclidean position
change across all endpoints was 19.33 nm. At this scale the trace and map
lookup yielded byte-identical dose arrays for this orbit. That agreement
need not hold near a map grid boundary. The separate uniform-spin ITRF control
took 3.414 s after the change and 3.411 s before it. The two sources
use different Earth rotation models.
