# CARA collision probability reference cases

The source is NASA CARA Analysis Tools release 2026.12, commit `4d1d54e69f8c425084c6b9dba0ff76ed9201badd`. NASA supplies the data under NOSA 1.3. This directory includes the advanced conjunction-risk and 3D-Nc agreements, since the Alfano comparison CSV lives in the Pc3D utilities and upstream supplies no per-file license map. Copyright United States Government as represented by the Administrator of NASA. The Elixir implementation is independent. [Pinned NASA source](https://github.com/nasa/CARA_Analysis_Tools/tree/4d1d54e69f8c425084c6b9dba0ff76ed9201badd)

Run `python dev/cara.py /path/to/pinned/checkout` from this package with Python 3.11, openpyxl 3.1.5 and xlrd 2.0.2. Run `python dev/golden.py` with mpmath 1.3.0 to regenerate the independent 65-digit comparisons. The SHA-256 manifest identifies every original input by its upstream path.

* The 53 CDMs use EME2000, independence and unscaled RTN covariances. The workbook supplies the combined radius in `HBR_m` and the linearly adjusted reference in `Pc2D`. The compressed `messages.json.gz` keeps all 53 original texts. For 30580/19175, the producer profile retains OBJECT1’s `CD_AREA_OVER_MASS = -0.048677` and `SEDR = -0.000001` at lines 48 and 50. The computed Pc remains 5.668783826624763e-7.
* `samples.json.gz` contains all 34 original SampleCDMs test inputs. The regression verifies each SHA-256 and pins 54 velocity labels, 432 NaN placeholders, 41 international designators and 28 incomplete KVN percent units. Omitron07 decodes strictly. In the 18 mislabeled inputs both relative vectors match object 1 minus object 2 in object 1’s RTN frame. The reader preserves that direction. Independent state and covariance comparisons use the 19 Alfano and Omitron rows in `offset_variation.json`.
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

## Common scaling and offset variation

Run `python dev/max_reference.py` for the 50-digit finite-disc maxima and `python dev/variation_reference.py /path/to/pinned/checkout` for the independent offset diagnostics. The former solves for zero Gaussian flux across the disc boundary, using a Bessel ratio for isotropic covariances and numerical circular integration otherwise. The latter uses SciPy DOP853 with the Cartesian variational equations, 10,001 sample times including both ends, local extremum refinement, and conditional Gaussian quadrature. It evaluates the Coppola conditional variance at 40 digits before constructing the time grid. Versions are Python 3.11, SciPy 1.17.1, NumPy 2.4.6, mpmath 1.4.1, xlrd 2.0.2 and openpyxl 3.1.5.

The 84 rows include the 53 workbook CDMs, 19 Omitron and Alfano sample messages, and 12 full-precision TCA spreadsheets. The supplementary Alfano spreadsheets can have different upper and lower position/velocity entries, up to 1.23e-9 in km-based units for case 6. The exported and integrated matrices use their arithmetic mean. The fixture records original source SHA-256 values in `sources`. Test08 uses the 20 m radius in the published 3D disagreement test. Omitron 01–06 use the radii in the two-body MC unit tests. Published MC probabilities and expected collision counts use separate fields. Monte Carlo confidence intervals belong to the published samples. [Pinned upstream distribution](https://github.com/nasa/CARA_Analysis_Tools/tree/4d1d54e69f8c425084c6b9dba0ff76ed9201badd)

All nine workbook cases with nominal Pc ≥ 1e-7 and a lower 95% MC bound at least 2.5 times nominal exceed the 0.8 variation boundary. Over 82 defined cases the largest relative extremum difference above 1e-300 is 3.86e-7. Omitron 07 has an indefinite combined position covariance. Spreadsheet 12 has zero relative speed. Omitron 06 gives nominal Pc 0.11325 and a published MC probability of 0.24098, with V = 0.406. Omitron 08 gives V = 15.15. Its published curvilinear result is 1.92712e-5 and nominal Pc is 2.26608e-20. Hall's published Aqua and Van Allen illustrations have V ≈ 0.013 and 3.2, respectively. These are different conjunctions from the pinned inputs. [Hall, 2019](https://ntrs.nasa.gov/citations/20190028900)

## Expected collision counts

Run `python dev/pc3d_reference.py /path/to/pinned/checkout` in the same Python environment as the variation generator. `pc3d.json` records SHA-256 hashes for the source files. The published workbook supplies Nc3D, the aggregate violation column, SDMC hits, trials and 95% bounds. The [Alfano CSV](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DistributedMatlab/ProbabilityOfCollision/Pc3D_Hall_Utils/Output_AlfanoTestCases_Pc3D/A09TestCases_01_12_Distributed.csv) supplies the three-dimensional and Monte Carlo results. The supplementary workbook supplies the integration limits ±A09_FinalTime_s. States come from the same spreadsheets as the variation fixture. Cases 9 and 10 illustrate why the window matters. Their nominal Pc values agree, but extending the half-window from 10,800 to 21,600 seconds changes the expected count from 0.280 to 0.364. Initial overlaps are separate from inward crossings.

All twelve 3D inputs mirror the lower Cartesian covariance triangle. In case 6 the arithmetic mean used for variation has minimum eigenvalues −6.09e−14 and −3.66e−14 in km and second coordinates. Both lower triangles give positive definite matrices. CARA's `GetAlfanoTestCases.m` passes the raw asymmetric matrices and `EquinoctialMatrices.m` averages the triangles after the linear covariance transform. In exact arithmetic this is equivalent to transforming the average. Our input convention avoids modifying an indefinite covariance inside the estimator. The case 6 relative count difference is 0.000334, within the published 0.001 regression tolerance.

The 53 workbook and 12 Alfano counts all meet that tolerance. The two workbook duration or offset warnings agree with both nonzero `ViolationsNc3D` entries (48901/48903 at 23:50:30 and 01:25:35). The aggregate column cannot validate each indicator separately. For the Monte Carlo comparison, the generator inverts two-sided equal-tail exact binomial tests at 1e−3 and 1e−6 using the published integer counts. No comparison fails at 1e−6. Four of 65 estimates fall outside the published 95% intervals, versus 3.25 expected on average under exact agreement.

| Pair or case | Estimated Nc | Published 95% interval | Two-sided p |
|---|---:|---:|---:|
| 25994/37558 | 0.0211904104 | 0.0211904395–0.0220329925 | 0.04998 |
| 40115/30660 | 0.0001072265 | 0.0001030235–0.0001072012 | 0.04732 |
| 43613/52010 | 1.64475e−7 | 1.37996e−7–1.62237e−7 | 0.02115 |
| Alfano 12 | 0.0024415474 | 0.0024131039–0.0024323849 | 0.000135 |

Only case 12 fails at 1e−3. It has identical nominal velocities and several flux peaks. The integrated count agrees with the published 3D calculation to better than 1e−7 relative. A count of entries can include repeated contacts and the peak-overlap model uses local linearizations. This comparison cannot isolate which effect explains the Monte Carlo difference. The result requires review.

## Curvilinear usage indicators

Run `python dev/usage_reference.py /path/to/pinned/checkout` after generating `pc3d.json`, using the Python 3.11 environment and exact package versions listed under offset variation. The generator reads the same source messages, workbook and spreadsheets, with the lower covariance triangles from the count fixture. The `sources` map in `usage.json` records SHA-256 hashes of upstream inputs. The data agreements above apply.

The [workbook](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DataFiles/PcTestCaseCDMs/CARA_PcMethod_Test_Conjunctions.xlsx) publishes `ViolationsPc2D`. The [upstream test](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DistributedMatlab/ProbabilityOfCollision/UnitTests/PcMultiStep_UnitTest.m#L160) checks only whether it is positive. All 53 flags agree, including 24 zeros, 26 codes of 100 and three of 111. Reading the digits as Inaccurate, Offset and Extended also matches every case. This encoding is inferred. The data cannot distinguish the order of the last two digits.

The numerical values come from an independent implementation of [UsageViolationPc2D](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DistributedMatlab/ProbabilityOfCollision/Utils/UsageViolationPc2D.m). Python uses complex-step derivatives of the two-body equinoctial solution, a product of Gaussian precisions for peak overlap and a normalized least-squares fit. The Rust implementation uses analytic derivatives and a covariance-sum gain. Both use the same overlap iteration schedule, tolerance change after iteration 35 and energy-limiting step halving. This comparison checks the fit and overlap fixed point under those choices. Evidence for agreement with CARA’s own `PeakOverlapPos` implementation comes from the 53 published aggregate flags and the 0.1% Nc3D comparison using the same Rust solver. The two implementations agree on all 84 outcomes and all successful refinement levels. Seven pairs lack positive definite covariances, two have nonpositive curvature and one has zero relative speed. No input takes the non-decreasing extrapolation branch or exhausts refinement.

| Quantity over 74 converged cases | Largest difference | Test tolerance |
|---|---:|---:|
| Extended, absolute | 1.69e−7 | 1e−5 |
| Offset, absolute | 9.42e−8 | 1e−5 |
| Inaccurate, absolute | 3.42e−6 | 1e−5 |
| Log factor, absolute | 4.43e−5 | 1e−4 |
| High proxy, relative | 4.37e−5 | 1e−4 |

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.

The sealed [member source index](member_sources.json) maps each data file to its generator and upstream input hashes. The descriptor pins both MATLAB unit tests. The variation reference includes its own source map, covering three additional files beyond the shared lock. The PcCircle sweep is graded against the independent projected integral. The published spread is informational. The linear interval uses the asymmetric radius terms in Coppola, AAS 12-248, equations 15–16, with the CARA inverse complementary error function at γ = 1e−16.
