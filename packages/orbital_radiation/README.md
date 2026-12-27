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

```elixir
q = Regions.quantity(model, :integral, energy_mev: 10, earth_orientation: timeline)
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
