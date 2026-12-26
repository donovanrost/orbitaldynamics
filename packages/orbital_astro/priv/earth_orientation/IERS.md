# IERS sub-daily terms

This is an independent derived work. It is neither IERS Conventions software nor
distributed or endorsed by the IERS Conventions Center. The original routines
and test cases are copyright © 2008 IERS Conventions Center. The
[software licence](IERS_CONVENTIONS_LICENSE) applies. Please acknowledge use
of the software in publications that include results obtained with it.

Sources are the IERS Conventions (2010) [Chapter 5](https://iers-conventions.obspm.fr/chapter5.php)
and [Chapter 8](https://iers-conventions.obspm.fr/chapter8.php). The archived
[Fortran sources](https://github.com/DSOlab/iers2010/tree/658fadbead71125a11525ab49ae12c37668c5b52)
used here are `test/fortran/{CNMTX,ORTHO_EOP}.F` and
`fortran_impl/{PMSDNUT2,UTLIBR}_D0.F`. The reference examples in
`test/fixtures/iers_subdaily` come from their headers.

* R. Eanes' CNMTX gives the 71 rows of `ocean.txt` in source order, retaining
  order m, amplitude, phase and frequency (rad/day). Degree is always two.
  `orthoweights.txt` contains ORTHO_EOP's three columns, each split into
  two rows of six. With A = H cos α and B = −H sin α, the sum of the samples
  at ±2 days multiplies both by 2 cos(2f). Their cross differences multiply
  them by 2 sin(2f). `Subdaily` contracts these factors with the weights at
  compile time and differentiates the remaining 71 harmonics analytically.
* `polar_libration.txt` keeps the ten quasi-diurnal PMSDNUT2 rows (IBAND=1).
  The observed poles already include long-period and secular terms.
  `ut1_libration.txt` keeps all eleven UTLIBR rows. Each row starts with
  multipliers of GMST82 + π, l, l′, F, D and Ω. The remaining sine and cosine
  pairs describe xp and yp in µas, or UT1 and LOD in µs and µs/day.
  The period column is omitted. Arguments use one TT date and the analytic
  rates of the GMST and fundamental argument polynomials. The tabulated
  LOD and negative UT1 derivative differ by 0.259 and 0.184 µs/day in the
  two header examples because the columns are rounded separately. State
  transforms use the derivative.

## Station displacements

These independent adaptations use the same notice and licence above. The
[Chapter 7 routines](https://github.com/varenius/ascot/tree/affdd0b35bec9947e7e0ebde60ae175fcb5b6eb2/src/iers)
supply the DEHANTTIDEINEL model and STEP2DIU / STEP2LON rows in
`step2diu.txt` and `step2lon.txt`. The five integer multipliers precede
the four millimetre coefficients in routine order. Solid factors out
station longitude, combines the ST1IDIU, ST1ISEM and ST1L1 corrections in
a local basis and differentiates with a one-second stencil.

The [HARDISP sources](https://github.com/craigmillernz/pyhardisp/tree/f436adfa3de7e7650e5e20d9b8344e43eb9a31ad/src)
supply the 342 ADMINT Doodson rows and signed Cartwright–Edden amplitudes
in `admint.txt`. Admittance precomputes double-precision spline weights
at J2000. Ocean evaluates each epoch directly with analytic rates instead
of recurring on a uniform grid. Arguments uses the frame model's full
precision lunar polynomials for TDFRPH. Both models use UT1 for Earth
rotation. The reference cases in test/fixtures/station_motion come from
the routine headers and use UTC for the hour angle.

## Geopotential

The [2018 revision of Chapter 6](https://iers-conventions.obspm.fr/content/chapter6/icc6.pdf)
supplies the numerical tables. The above notice applies to derived work.
The table values were cross-checked against the
[Orekit 13.1.7 transcription](https://github.com/CS-SI/Orekit/tree/13.1.7/src/main/resources/assets/org/orekit/IERS-conventions/2010).

* `love.txt` lists n, m, real, imaginary and plus Love numbers from Table 6.3.
* `gravity_frequency.txt` combines Tables 6.5a–c. Each row gives Doodson
  number, frequency in degrees/hour, six Doodson and five Delaunay
  multipliers, real and imaginary Love corrections and in-phase and
  out-of-phase amplitudes in 10⁻¹². The multipliers and printed amplitudes
  drive the computation. Printed rates differ from GMST06 rates by up to
  0.000012°/h except 185.355 (0.000072°/h). The two printed 6.5c real
  corrections do not reproduce the listed amplitudes with HARDISP heights.
* `gravity_admittance.txt` lists the 81 numeric astronomical heights
  in Table 6.7, with pivot pairs where given. M4 has no tabulated height.
  For 117.655 use Q1 (135.655), and for 245.555 and 245.645 use 2N2
  (235.755), consistent with adjacent rows. The printed 135.455 and
  237.755 do not exist in the table.
