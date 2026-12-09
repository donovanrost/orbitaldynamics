# CARA collision probability reference cases

The source is NASA CARA Analysis Tools release 2026.12, commit `4d1d54e69f8c425084c6b9dba0ff76ed9201badd`. NASA supplies the data under NOSA 1.3. This directory includes the advanced conjunction-risk and 3D-Nc agreements, since the Alfano comparison CSV lives in the Pc3D utilities and upstream supplies no per-file license map. Copyright United States Government as represented by the Administrator of NASA. The Elixir implementation is independent. [Pinned NASA source](https://github.com/nasa/CARA_Analysis_Tools/tree/4d1d54e69f8c425084c6b9dba0ff76ed9201badd)

Run `python dev/cara.py /path/to/pinned/checkout` from this package with Python 3.11, openpyxl 3.1.5 and xlrd 2.0.2. Run `python dev/golden.py` with mpmath 1.3.0 to regenerate the independent 65-digit comparisons. The SHA-256 manifest identifies every original input by its upstream path.

* The 53 CDMs use EME2000, independence and unscaled RTN covariances. The workbook supplies the combined radius in `HBR_m` and the linearly adjusted reference in `Pc2D`. The compressed JSON stores the text read by the production decoder. For the sole 30580/19175 row the generator removes the optional negative drag parameters `CD_AREA_OVER_MASS = -0.048677` and `SEDR = -0.000001` rejected by the wire reader. Both are independent of Pc; the manifest retains the original file hash.
* Alfano's full-precision TCA spreadsheets provide the inertial states and covariance blocks. The CSV supplies HBR in metres and `CARA_Pc2D`. The two objects in case 12 have identical velocities. CARA records NaN and the library returns a zero-relative-speed error.
* Omitron vectors and the circular HBR sweep come from the MATLAB PcCircle unit tests. The printed near-symmetric matrices use the lower triangle. Test07 exercises recorded covariance remediation and a zero probability. The two Coppola time checks come from the CARA LinearConjDuration unit test.
* The independent stress cases use an isotropic Bessel integral or an analytical radial integral for a centered anisotropic Gaussian. The Omitron oracle uses a high-precision eigensystem and split tanh-sinh integration. The table gives the published and independently integrated probabilities. The Omitron unit cases use the full displacement at the supplied epoch. Projecting to linear TCA changes case 1 by 1.88e-8 relative. For the sweep, the minor dispersion is only 18.6 m versus 123 km on the major axis. The minor eigenvalue is sensitive to roundoff, and fixed 64-node quadrature misses narrow chord transitions at kilometre radii.

| Case | Radius (km) | CARA PcCircle | Independent projected integral |
| --- | ---: | ---: | ---: |
| Omitron 1 | 0.020 | 2.70602347657e-5 | 2.70602352736e-5 |
| Sweep | 0.010 | 2.51493970172e-15 | 2.51493972761e-15 |
| Sweep | 0.100 | 1.23231281640e-5 | 1.23231282664e-5 |
| Sweep | 1 | 0.00634331877318 | 0.00634262349642 |
| Sweep | 3 | 0.0191788465746 | 0.0191735565280 |
| Sweep | 10 | 0.0638982163465 | 0.0639051525580 |
| Sweep | 30 | 0.190066342251 | 0.190100862079 |

The screening regression ingests the same 53 message texts with the example originator policy. The combined CARA HBR comment agrees with the workbook in all 53 cases. The sum of the two exclusion radii agrees in one case. Run `mix run dev/screening_example.exs` from `orbital_conjunction` to regenerate the distribution's single-update screening report from the first message in lexicographic key order.
