# Tidal gravity

`GravityField` adds fully normalized, time-dependent coefficients to a
static gravity model. The corrections have their own degree and order.
They may extend beyond the static field. The force rotates the position
into ITRF once, adds the static and tidal accelerations there, and rotates
the sum back to EME2000. It does the same for the analytic Cartesian
Jacobian, holding time fixed. The velocity block is zero. There are no
estimated tide parameters.

## Configure the force

Start with the [prepared field and timeline](numerical_propagation.md#static-spherical-harmonic-gravity).
Use a local, caller-supplied SPK and an EOP timeline covering the arc.
The example uses km, seconds, and GM in km³/s². Replace the example
constants, labels and epoch with those of your sources.

```elixir
alias Orbital.Astro.Environment.Ephemeris
alias Orbital.Astro.ForceModels.GravityField
alias GravityField.TideTable
alias Orbital.Foundation.Epoch

{:ok, kernel} = Ephemeris.load(spk_path)
body = fn target, gm ->
  {:ok, handle} = Ephemeris.prepare(kernel, target, :earth, {first_epoch, last_epoch},
    axes: :eci_j2000, outputs: :position)
  {handle, gm, "example constants"}
end
{:ok, ocean} = TideTable.load(ocean_path, :ocean, degree: 30, order: 30, admittance: :iers)
{:ok, pole} = TideTable.load(desai_path, :desai, degree: 6)

tides = [
  coefficient_epoch: Epoch.new!(0, :tt),
  solid: [sun: body.(:sun, 1.32712440018e11), moon: body.(:moon, 4902.800066), step2: true],
  solid_pole: true,
  ocean_pole: pole,
  ocean: ocean
]
opts = [field: field, body_frame: {:iers, timeline}, tides: tides]
{:ok, force} = GravityField.prepare(opts, scenario)
{:ok, deltas} = GravityField.tide_coefficients(force, Epoch.to_seconds(scenario.initial_state.epoch))
forces = [{GravityField, opts}]
```

Omit any contribution to disable it. Omit `tides` for the static field.
The diagnostic returns direct `{degree, order} => {ΔC, ΔS}` pairs, including
the signed permanent correction. The force description records model
choices, source digests, constants, truncations and interpolation settings.
The timeline binds the EOP and leap data. Prepared Sun and Moon positions
are geocentric and geometric, with the SPK adapter's EME2000 bias and the
default circular TT–TDB conversion. Uniform rotation is unsupported.
Pole tides require polar motion from fixed parameters or a series.

## Conventions

The [IERS Conventions, Chapter 6](https://iers-conventions.obspm.fr/content/chapter6/icc6.pdf)
define the anelastic response to the Sun and Moon at degrees two and three,
including the degree-four plus terms. Step 2 defaults to true and applies
all 71 frequency corrections using GMST06 plus π and the Delaunay angles.
See the [numerical tables and transcription notes](../priv/earth_orientation/IERS.md#geopotential).

For a tide-free field the whole response is added. For a zero-tide field
the force removes the permanent part of the same step-1 response. That
adds **+4.20067548472 × 10⁻⁹** to ΔC₂₀ using k₂₀ = 0.30190.
EGM2008's own conversion constant −4.1736 × 10⁻⁹ serves a different
purpose. Solid tides reject mean tide and require an explicit
`assume_tide_system: :zero_tide` or `:tide_free` for an unknown system.
The required TT coefficient epoch identifies the static reference.
**No secular extrapolation is applied.**

Both pole responses use the 2018 secular pole. With t in Julian years
from J2000 TT, m₁ = xp − (0.055 + 0.001677t) and
m₂ = (0.3205 + 0.003460t) − yp in arcseconds. Choose `ocean_pole: :degree2`
for equation 6.24 or supply a Desai table for equation 6.23. The latter
converts wobble to radians, uses γ = 0.6870 + 0.0036i and the constants
from the Desai 2004 check file. Its R₂ = 2.6871735998 × 10⁻⁴ reproduces
the MJD 53005 check. Its unit-wobble C₂₁ response is −2.177395 × 10⁻¹⁰,
within 4.1 × 10⁻¹⁴ of the published short formula.

## Local input formats

`TideTable.load/3` streams a file. `TideTable.parse/3` accepts the same
bytes. Supply `degree` from 2 through 360. Order defaults to degree.
The readers hash the entire input, reject duplicate records and exclude
degree one for the centre-of-mass frame. Parse errors identify the
one-based line, field and reason. A global configuration error uses line 1.
Provide source `mu_km3_s2` and `radius_km` to apply the degree-dependent
factor (GMsource/GMfield)(Rsource/Rfield)ⁿ. Ocean coefficients default
to field constants. Desai defaults to 398600.4418 and 6378.1366.

* Ocean input is the IERS potential table with columns
  `Doodson Darw l m DelC+ DelS+ DelC- DelS-`. The heading
  `Coefficients ... (unit = 10^-11)` specifies the multiplier.
  Otherwise supply `unit: 1.0e-11`. Conflicts fail. Use potential
  coefficients with phase conventions already applied. Height grids
  and per-wave GFC files require conversion elsewhere. Absent wave
  terms are zero. The two zonal C terms add, and Sₙ₀ is always zero.
  For example EOT11a OM1 uses two halves of 2.56447 × 10⁻¹¹ for C₂₀,
  consistent with 5.128930 × 10⁻¹¹ in its GFC file. The IERS v1.3.0
  FES2004 potential release uses 10⁻¹¹. An older BIPM copy says
  10⁻¹² and reverses Om1, Om2, Sa and P1. Use the v1.3.0 release.
* Desai input has columns `n m AReal BReal AImag BImag`. Supply every
  retained term and a `load_love` map keyed by integer degree above six.
  The defaults for degrees 2–6 are −0.3075, −0.195, −0.132, −0.1032
  and −0.0892. An explicit map can also override them for comparison
  with another load model.
* Ocean admittance defaults to `:none`. The `:iers` option adds missing
  Table 6.7 constituents whose two pivots are present, using equation
  6.16 and J2000 argument rates. For a model-specific matrix use
  `{:ok, a} = GravityField.Admittance.parse(matrix_bytes, majors, waves)`
  and pass `admittance: a`. Each axis is a list of Doodson strings.
  Each whitespace-separated row corresponds to a major in file order.
  Columns cover all waves, including an identity column for each major.
  Sparse weights combine the phase factors before summing the spatial
  coefficients. Station loading shares the phase calculation and keeps
  its separate HARDISP amplitude interpolation.

Full files stay with the caller. Check distribution rights before sharing
models. The IERS FES2004 and Desai files, COST-G benchmark and TU Graz
conversions do not carry clear redistribution grants in the files used
here. The upstream EOT11a grids and FES2014 products have their own
attribution terms. No model is downloaded by the library.

## Evaluation and verification

Choose `evaluation: :direct` for raw coefficients at every stage or
`:interpolated` for six-point Lagrange interpolation on a fixed 180 s
TT grid anchored at J2000. The default is direct for the two built-in
pole terms alone and interpolated when solid, ocean or Desai is present.
One process retains the last six derivative tables for one prepared force
and output layout. A cache miss evaluates the same absolute nodes. The
Elixir implementation weights the node responses at the **current**
position, which is equivalent by linearity to weighting the channels.
The native implementation interpolates channels in one basis pass through
degree 120. Larger models use dirty CPU calls. Missing support knots
trigger direct evaluation. Query coverage is always checked first.
For best throughput prepare at least 540 s of extra coverage at either end.

The [sealed Orekit comparison](../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_tidal_gravity/README.md)
covers individual coefficients, accelerations and Jacobians. A separate
DE440s and finals test exercises the actual force. For the combined small
fixture sampled every 137 s through one day including the endpoint, the
largest direct versus interpolated acceleration difference was
5.48 × 10⁻¹⁸ km/s² at the final EOP day boundary. The test limit is
6 × 10⁻¹⁸ km/s². This empirical limit is specific to the fixture.

### Independent COST-G check

The [COST-G software comparison](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/)
provides an orbit, rotations and reference ICRF accelerations on 2008-07-03.
The offline integration test samples every 30th row (96 epochs at 900 s).
It uses the supplied rotation and polar motion in both passes. The first
pass uses the supplied Doodson angles, the second the library's GMST06 at
UT1 and Delaunay arguments. The first supplied sidereal angle agrees with
GMST82 at UTC to 2 × 10⁻¹⁰ rad. UT1−UTC of −0.44514 s changes that angle
by about −3.25 × 10⁻⁵ rad. Pole responses are independent of sidereal
argument choice. The solid comparison uses DE440s in place of DE421
and includes 6.5c. Ocean potential files round to 10⁻¹⁶ in normalized
coefficients, so exact recovery of full-precision GFC results is not
expected. Desai uses the supplied loading numbers at every degree.

Absolute error is the norm of the acceleration difference in m/s².
Relative error divides each norm by that epoch's reference norm before
computing the RMS and maximum.

| Model | Arguments | RMS absolute | Max absolute | RMS relative | Max relative |
|---|---|---:|---:|---:|---:|
| 04solidEarthTide | supplied | 1.673e-15 | 2.489e-15 | 5.956e-09 | 8.758e-09 |
| 04solidEarthTide | library | 5.423e-13 | 6.315e-13 | 1.958e-06 | 2.273e-06 |
| 05poleTide | supplied | 2.457e-16 | 3.58e-16 | 3.618e-08 | 1.259e-07 |
| 05poleTide | library | 2.457e-16 | 3.58e-16 | 3.618e-08 | 1.259e-07 |
| 06oceanPoleTide | supplied | 2.238e-16 | 4.955e-16 | 1.722e-07 | 3.744e-07 |
| 06oceanPoleTide | library | 2.238e-16 | 4.955e-16 | 1.722e-07 | 3.744e-07 |
| 10oceanTide_eot11a_M2 | supplied | 8.964e-14 | 2.21e-13 | 7.803e-06 | 3.09e-05 |
| 10oceanTide_eot11a_M2 | library | 4.15e-12 | 1.258e-11 | 0.0001152 | 0.000385 |
| 10oceanTide_eot11a_18major | supplied | 4.223e-13 | 9.45e-13 | 2.647e-05 | 0.0002114 |
| 10oceanTide_eot11a_18major | library | 6.299e-12 | 1.863e-11 | 9.283e-05 | 0.0003662 |
| 10oceanTide_eot11a_with256Admittance | supplied | 5.542e-13 | 1.343e-12 | 3.059e-05 | 0.0002117 |
| 10oceanTide_eot11a_with256Admittance | library | 6.183e-12 | 1.809e-11 | 9.273e-05 | 0.0003879 |
| 11oceanTide_fes2014b_34major | supplied | 5.385e-13 | 1.216e-12 | 2.364e-05 | 0.0001063 |
| 11oceanTide_fes2014b_34major | library | 6.401e-12 | 1.942e-11 | 9.016e-05 | 0.0002902 |
| 11oceanTide_fes2014b_with361Admittance | supplied | 6.381e-13 | 1.462e-12 | 2.799e-05 | 0.0001878 |
| 11oceanTide_fes2014b_with361Admittance | library | 6.172e-12 | 1.896e-11 | 9.62e-05 | 0.0004888 |

To reproduce, place the linked files in one directory with their original
basenames. From the repository root, build the gravity NIF, then run

```sh
packages/orbital_astro/native/gravity_field/build
COST_G=/path/to/input DE440_KERNEL=/path/to/de440s.bsp tools/test --jobs 1 --only-changed orbital_astro -- test/orbital/astro/force_models/cost_g_test.exs --include integration
```

| Source | SHA-256 |
|---|---|
| [00orbit_itrf.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/satellite/00orbit_itrf.txt) | `ff7d151c16fdfe325d1d3a50ca59d260be73d122711ef2297b6fe98994b1b783` |
| [01earthRotation_interpolatedEOP.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/satellite/01earthRotation_interpolatedEOP.txt) | `71bc568122fac59aceb3535c017ed4e3289a9c942b36538e7d09236be318f017` |
| [01earthRotation_rotaryMatrix.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/satellite/01earthRotation_rotaryMatrix.txt) | `01b14f1794776219c605fe4fa4070b5d5f6a6bc6b7423d4bc90f778de747bdcf` |
| [04solidEarthTide_icrf.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/satellite/04solidEarthTide_icrf.txt) | `90600c06eff1012b791c9484713ef5f9d0210ee3af56ece64175342915deecef` |
| [05poleTide_icrf.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/satellite/05poleTide_icrf.txt) | `75cd5300240174c51b4954e23d23bcf6984940cf4186a7ba76168bb629fa4893` |
| [06oceanPoleTide_icrf.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/satellite/06oceanPoleTide_icrf.txt) | `cac56642ec8379c3bbb0d907bf4d0d97ed1f3add1ce56f5d6265d82788fb348a` |
| [10oceanTide_eot11a_18major_icrf.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/satellite/10oceanTide_eot11a_18major_icrf.txt) | `4807fae494fccdcbb95326434450b4350a56e3814b1200a39707d15849beb556` |
| [10oceanTide_eot11a_M2_icrf.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/satellite/10oceanTide_eot11a_M2_icrf.txt) | `c80fd2af9abcf78792038b35daf273dea45ae76f643f5e7cde7734fce4c107f7` |
| [10oceanTide_eot11a_with256Admittance_icrf.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/satellite/10oceanTide_eot11a_with256Admittance_icrf.txt) | `09e4c7d1c6f3cfaece371f101083b8c2eb7f6a878ff29972e5880c1101824f65` |
| [11oceanTide_fes2014b_34major_icrf.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/satellite/11oceanTide_fes2014b_34major_icrf.txt) | `2a2ccb7c5dc9890b54e9efdb33e1a8c62aeb6d75e53e2869415f1425166e61e9` |
| [11oceanTide_fes2014b_with361Admittance_icrf.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/satellite/11oceanTide_fes2014b_with361Admittance_icrf.txt) | `2795cddec3ca948445d3a89d7105ced523a3e6512499bcd913d1d1659c570572` |
| [90doodsonArguments.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/satellite/90doodsonArguments.txt) | `1ad54e14123815a52c4012b38ca095c46a9d2304990bb833f110e6a15cead8aa` |
| [Load_Love2_CM.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/models/Load_Love2_CM.txt) | `615401509a243a5221c9a09b66e852791382ab8c063f97d0e9dba3f6917121b9` |
| [admittance.linear.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/models/EOT11a_oceanTide/data/admittance.linear.txt) | `32ece9ea8bcbcd0a89cdf141241a529e28cc4dcdce0ea968a61516962d85384c` |
| [admittanceTides.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/models/FES2014b_oceanTide/admittance/admittanceTides.txt) | `4b37d2c703d77134187bdacd29afaf5481c596594bc5e1e188e9480eb7518965` |
| [de440s.bsp](https://naif.jpl.nasa.gov/pub/naif/generic_kernels/spk/planets/de440s.bsp) | `c1c7feeab882263fc493a9d5a5b2ddd71b54826cdf65d8d17a76126b260a49f2` |
| [desaiscopolecoef.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/models/desaiscopolecoef.txt) | `2c3cba5bc9c79e2eef9d3cf4e1b8686dbb8f1102975e53d1464ece9bb082aedc` |
| [fes2014b_admittance_linear_linear.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/models/FES2014b_oceanTide/admittance/fes2014b_admittance_linear_linear.txt) | `e8f118e9dbf9a7a3aa53cac222b9f92d15892bf6af8861f48e2ab533589ab39f` |
| [mainWithAdmittance.m](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/models/EOT11a_oceanTide/mainWithAdmittance.m) | `19613945ff6288a97ed965871c565ca9e0237a5ba6d73458e241d07164b61d35` |
| [oceanTide_EOT11a.potential.iers.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/models/EOT11a_oceanTide/oceanTide_EOT11a.potential.iers.txt) | `8371051c56b3bc8244d3be5cb30c496470ae36d42c859b7f18ed8361815909f8` |
| [oceanTide_FES2014b.potential.iers.txt](https://ftp.tugraz.at/pub/ITSG/COST-G/softwareComparison/models/FES2014b_oceanTide/oceanTide_FES2014b.potential.iers.txt) | `e326a46d8ed0720b4dcdb7d749a602e8c7ef647ad93a041343934a378487c7ba` |

## One-day orbit effect

Run the [benchmark](../../orbital_bench/dev/tidal_gravity.exs) from
`packages/orbital_astro` after building the gravity NIF. Set `COST_G` as
above. It needs the local FES2014b potential table, Desai file and load
Love numbers. The fixture starts at 2026-11-01 00:00 UTC, uses the
DE440s excerpt and four finals rows with subdaily corrections disabled,
and propagates a circular 500 km, 97.4° orbit by fixed 20 s RK4 steps.
The degree-70 synthetic field has only the monopole and C₂₀ nonzero.
FES2014b and Desai are truncated to 30 × 30. The major-wave model has
34 constituents. The Table 6.7 option brings the total to 89.

Final position differences in metres use the static orbit's radial,
along-track and normal axes. Each row changes only the listed terms.

| Contribution | Norm | R | T | N |
|---|---:|---:|---:|---:|
| Solid step 1 | 6.37766 | −0.04968 | −4.84573 | 4.14620 |
| Solid steps 1 and 2 | 6.19601 | −0.04952 | −4.64856 | 4.09622 |
| Solid pole | 0.04018 | −0.00048 | −0.04016 | 0.00141 |
| Ocean pole, degree two | 0.00542 | −0.00006 | −0.00542 | 0.00019 |
| Ocean pole, Desai | 0.00149 | −0.00016 | 0.00146 | 0.00025 |
| Ocean majors | 9.12313 | −0.05264 | 9.12126 | −0.17718 |
| Ocean with admittance | 8.93071 | −0.04150 | 8.92847 | −0.19526 |
| All with Desai and admittance | 5.76424 | −0.09165 | 4.24120 | 3.90261 |

The opposing along-track effects partially cancel. The direct and
interpolated combined runs ended within 5 μm of one another. These
differences depend on orbit, epoch and spectrum. For scale, the seven-day
[Orekit solid-tide test](https://github.com/CS-SI/Orekit/blob/13.1.7/src/test/java/org/orekit/forces/gravity/SolidTidesTest.java)
reports about 44 m, and its [ocean test](https://github.com/CS-SI/Orekit/blob/13.1.7/src/test/java/org/orekit/forces/gravity/OceanTidesTest.java)
about 3.7 m for a different orbit and smaller ocean field.

## Evaluation cost

Measurements on an Apple M1 Pro, OTP 29 and Elixir 1.20.4. For the
static regression check, both versions ran in the same VM with their
respective release NIFs and the same nominal EOP timeline. Each pair
alternated execution order over 41 rounds, sharing the immutable Elixir
tables. The last result of each timed block was checked for exact equality.
Times below are median μs per call. The largest median paired cost ratio
was 1.010.

| Backend | Degree | Acceleration before | After | With partials before | After |
|---|---:|---:|---:|---:|---:|
| native | 20 | 3.13 | 3.12 | 4.76 | 4.59 |
| elixir | 20 | 10.41 | 10.39 | 21.68 | 21.64 |
| native | 70 | 9.66 | 9.66 | 18.49 | 17.02 |
| elixir | 70 | 87.27 | 87.21 | 187.24 | 187.00 |
| native | 120 | 21.77 | 22.03 | 44.46 | 40.31 |
| elixir | 120 | 242.17 | 242.60 | 526.40 | 527.12 |

For the end-to-end force comparison, the benchmark uses the finals series
and SPK above. Each timing cell gives **acceleration μs / acceleration
with partials μs / one-day wall time s**. Per-call times are medians
of five runs with a 5 s epoch stride. Each arc has 17,280 force calls.
The baseline includes the terrestrial rotation. Tidal rows use static
degree 70. The Elixir timings include the original six-node cache lookup
before adding a same-interval fast path.

| Terms | Mode | Native | Elixir |
|---|---|---:|---:|
| Degree 20 | static | 7.24 / 9.13 / 0.077 | 22.36 / 47.07 / 0.386 |
| Degree 70 | static | 13.12 / 20.67 / 0.220 | 203.11 / 471.76 / 3.528 |
| Solid step 1 | direct | 17.31 / 25.59 / 0.452 | 246.33 / 573.73 / 4.237 |
| Solid step 1 | interpolated | 15.22 / 23.57 / 0.263 | 221.84 / 523.79 / 3.818 |
| Solid steps 1 and 2 | direct | 55.64 / 64.42 / 0.979 | 261.68 / 594.38 / 4.723 |
| Solid steps 1 and 2 | interpolated | 16.39 / 24.18 / 0.279 | 223.01 / 521.50 / 3.834 |
| Solid pole | direct | 15.11 / 23.81 / 0.220 | 211.71 / 496.94 / 3.699 |
| Solid pole | interpolated | 14.95 / 23.46 / 0.256 | 213.93 / 493.84 / 3.698 |
| Ocean pole degree 2 | direct | 14.98 / 22.96 / 0.259 | 210.11 / 488.47 / 3.655 |
| Ocean pole degree 2 | interpolated | 14.49 / 23.17 / 0.256 | 214.40 / 489.99 / 3.679 |
| Solid and both built-in poles | direct | 55.74 / 65.40 / 0.997 | 261.68 / 592.92 / 4.498 |
| Solid and both built-in poles | interpolated | 15.94 / 25.49 / 0.290 | 223.26 / 520.76 / 3.838 |
| Desai | direct | 21.10 / 43.10 / 0.394 | 1869.54 / 5017.91 / 32.535 |
| Desai | interpolated | 18.99 / 32.02 / 0.343 | 775.24 / 1675.68 / 11.942 |
| Ocean majors | direct | 76.29 / 99.94 / 1.371 | 5824.11 / 10747.08 / 100.774 |
| Ocean majors | interpolated | 20.56 / 33.87 / 0.372 | 928.73 / 1841.95 / 14.450 |
| Ocean with admittance | direct | 127.66 / 155.52 / 2.335 | 6094.28 / 10215.99 / 106.755 |
| Ocean with admittance | interpolated | 22.51 / 35.41 / 0.413 | 1039.15 / 2019.57 / 15.809 |
| All with Desai and admittance | direct | 178.89 / 200.84 / 3.166 | 6288.88 / 11654.36 / 109.101 |
| All with Desai and admittance | interpolated | 25.09 / 35.93 / 0.449 | 1021.72 / 1921.66 / 14.001 |
| Degree 120 | static | 25.86 / 44.73 / 0.410 | 1192.89 / 2811.52 / 20.671 |

Native acceleration with all corrections took 1.91× static, and solid
with both built-in poles took 1.21× static. These exceed the exploratory
1.25× and 1.10× targets. Interpolation reduced the full native cost from
178.89 to 25.09 μs. The remaining cost includes a second
smaller harmonic recursion, reading six sets of derivative channels
(about 200 KiB for acceleration alone) and constructing one new node
every 36 samples. A trial with six independent native evaluations
spent 67.12 μs per combined call on a 28.58 μs static baseline. Sharing
the tidal basis avoids five recursions. The static field remains separate
so tide degree and order can exceed its truncation and the static loop
keeps its fixed layout.
