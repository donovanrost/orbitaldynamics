# Orbital Conjunction

Compute the probability that two independently distributed Gaussian positions cross a circular combined hard-body region during one short, rectilinear encounter. Supply both states and their covariances at the same physical epoch near closest approach.

```elixir
alias Orbital.Conjunction
{:ok, result} = Conjunction.assess(primary, {:rtn, primary_km2},
                                  secondary, {:inertial, secondary_km2}, 0.010)
result.probability
```

Both states are Earth-centered `Orbital.Foundation.StateVector` values in a common inertial frame. Positions and velocities use km and km/s. Covariances are symmetric matrices in km², as lists or tuples of rows. Only the leading 3×3 position block enters the nominal calculation. RTN axes belong to the individual object. A catalog caller supplies the resolved position covariance and its declared frame.

`Orbital.Conjunction.Cdm.assess(decoded, radius_km: 0.010)` accepts a decoded CCSDS CDM. It reads each primary RTN triangle in m² and converts it to km². Without a radius override it requires both objects’ wire HBR fields in metres. The result records the radius and its source. For ITRF states, supply `frame_provider:` with Earth orientation at TCA for the position and velocity transformation. Following CARA, the adapter constructs each RTN basis from the transformed inertial position and velocity. Mixed inertial frames require prior alignment. Provider-specific covariance factors, cross correlation and radius comments belong to the caller.

To read the [NASA CARA test inputs](test/fixtures/cara/README.md), call `Orbital.Ccsds.Cdm.decode(bytes, profile: :producer)`. The result of `Orbital.Conjunction.Cdm.assess/2` carries the message's `source_deviations`, empty for strict reads. Pc uses the object states and covariances. The negative drag estimates retained for 30580/19175 do not enter that calculation.

**Check direction before using reported relative vectors.** In the 18 CARA examples with velocity labelled in metres, relative position and velocity are object 1 minus object 2 in object 1’s RTN frame, opposite to the [CCSDS convention](https://ccsds.org/Pubs/508x0b1e2c2.pdf#page=18). The [producer profile](../orbital_ccsds/README.md#reading-producer-cdms) interprets the velocity unit as m/s and preserves all signs.

The Foster–Estes integral uses Alfano’s reduction to one dimension. The regular path evaluates 64 Gauss–Chebyshev nodes. Narrow covariances and large discs use segmented integration with tail-stable normal probabilities. The plane normal follows relative velocity. Projecting the miss displacement gives the rectilinear closest approach even for aligned or coincident positions. Zero relative velocity returns an error.

The result gives the signed linear TCA offset in seconds, relative speed, folded miss coordinates and standard deviations along the major and minor axes. It flags non-positive-definite primary, secondary and combined position matrices. It reports both raw projected eigenvalues and any clipping to `(1e-4 * radius_km)²`. A nonpositive major eigenvalue is an error. A singular projected covariance at zero radius is also rejected because its remediation floor is zero. Pass `npd: :reject` to reject a projected covariance that needs clipping.

`coppola_bounds_s` gives the linear encounter time interval relative to rectilinear TCA, using a tail parameter of 1e-16. It is unavailable for a non-positive-definite combined covariance. The optional offset variation diagnostic tests sensitivity to curvature and covariance evolution under two-body dynamics. Gaussianity remains an input assumption. [NASA CARA handbook](https://www.nasa.gov/wp-content/uploads/2024/01/oce-51-nasa-spacecraft-conjunction-assessment.pdf)

### Maximum probability and dilution

Pass `max_probability: true` to evaluate the finite circular disc with covariance `k²P`, where `P` is the nominal combined encounter-plane covariance. The scale `k` multiplies standard deviations. The nominal floor is applied once, preserving shape and orientation across scales. The search starts at the small-disc estimate (Mahalanobis miss divided by √2). For a whitened disc K, the probability equals the standard Gaussian mass of tK with t = 1/k. The set of pairs (z,t) with z ∈ tK and t > 0 is convex. Prékopa's theorem makes its Gaussian mass log-concave in t and the scale curve unimodal. [Alfano, 2005](https://doi.org/10.1007/BF03546350) · [Hejduk, 2016](https://ntrs.nasa.gov/citations/20160011560)

The result reports the nominal probability, maximum, maximizing scale and region. With the mean inside the disc, the supremum is 1 as k approaches zero. On the circle it is ½. A zero-radius disc has zero probability at every scale. A scale below 1 places nominal Pc on the dilution side. The `diluted?` flag also requires a relative gain greater than `tolerance` (default 0.001). To report the maximum within an analyst-supplied uncertainty range, use e.g. `max_probability: [scale_bounds: {0.8, 1.2}]`. Screening uses nominal Pc for its existing tier policy.

### Offset-from-TCA variation

Pass `offset_variation: true` with two full symmetric 6×6 covariances ordered by position (km) and velocity (km/s). RTN inputs use a block-diagonal, quasi-inertial rotation. For both orbits the library solves the universal-variable two-body Kepler equation and differentiates it to propagate the position covariance with the top three STM rows. At each offset it reprojects both the relative velocity and the miss. The interval is symmetric about TCA with half-width max(|τ₀|, |τ₁|, τ₁−τ₀). Sampling accounts for the half-width as a fraction of the shorter orbital period. It refines the sampled local extrema under a default cap of 513 Pc evaluations.

For direct state inputs the diagnostic finds the nearby two-body minimum of separation, starting from the linear TCA estimate. It verifies positive curvature, restricts refinement to four encounter half-widths around the estimate, and recomputes the bounds and Pc at the centre. CDMs use their declared TCA by default. Direct callers with an authoritative TCA can select `offset_variation: [centre: :declared_tca]`. The result records the centre source, its signed offset from the input epoch, and its probability. Extremum times are relative to that centre. The outer nominal Pc describes the original input epoch.

Hall's statistic is log₁₀(Pmax / ((Pcentre + Pmin)/2)). A value above the default 0.8 boundary flags a possible underestimate and requests review. The result includes the extrema, their offsets, sample count, half-width and threshold. A missing velocity covariance, unusable encounter plane, numerical failure or exhausted budget leaves nominal Pc available and records a reason. For non-positive-definite state covariances, a computable unremediated curve is labelled explicitly. Hall's additional remediated-curve comparison can increase the variation. The test provides a diagnostic over a finite sample and does not establish accuracy for all encounters. [Hall, 2019](https://ntrs.nasa.gov/citations/20190028900) · [Metric definition, slide 17](https://ntrs.nasa.gov/api/citations/20190028901/downloads/20190028901.pdf)

Hall calibrated the boundary on 43,595 conjunctions with median half-width 1.2 s and a central 95% range of 0.17–9.8 s. Check `half_width_over_period` and `half_width_s` for slow encounters. Alfano case 2 has a half-width of 2,935 s and V ≈ 0.036. CARA’s 10⁸-trial MC found 2.499 times nominal Pc (95% interval 2.495–2.503), and Alfano’s independent estimate was 2.529 times nominal. The boundary missed that approximately 2.5-fold underestimate. [CARA Alfano comparison](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DistributedMatlab/ProbabilityOfCollision/Pc3D_Hall_Utils/Output_AlfanoTestCases_Pc3D/A09TestCases_01_12_Distributed.csv)

Screening records both diagnostics under `recomputed`. Set `variation_boundary` or `dilution_tolerance` in the screening policy to override the defaults. A variation boundary crossing requires review. Dilution and unavailable variation are informational.

Run `tools/test --jobs 1 orbital_conjunction` from the repository root. Measured CARA comparisons appear in the [model validation report](../../docs/model_validation_report.md). The [fixture provenance](test/fixtures/cara/README.md) describes reproduction and reference differences.

### Curved encounters and expected collision count

At nominal TCA, supply two positive definite 6×6 state covariances and a positive combined radius. The optional diagnostic returns a separate `pc3d` map. The original `probability` remains the 2D result. The Rust kernel builds through Cargo with the package and runs on a dirty CPU scheduler. It uses no randomness or network data.

```elixir
{:ok, result} = Orbital.Conjunction.Cdm.assess(message,
  radius_km: 0.010, pc3d: [mode: :triggered])

# A specified interval also supports identical nominal velocities.
count = Orbital.Conjunction.Pc3D.evaluate(p, cp, s, cs, 0.010, {-1420, 1420})
```

Use `pc3d: true` for unconditional evaluation. With `pc3d: [mode: :triggered]`, the count runs if variation exceeds its boundary, variation is unavailable, or a usage check below triggers. Both modes record `pc3d.usage`. Omitting Pc3D avoids this work.

### When the 2D approximation needs refinement

The [CARA usage analysis](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DistributedMatlab/ProbabilityOfCollision/Utils/UsageViolationPc2D.m#L396-L920) compares rectilinear and curvilinear encounters. For relative position r, velocity v and combined position covariance A, the linear centre is T = −rᵀA⁻¹v / (vᵀA⁻¹v) and the width is σ = 1 / √(vᵀA⁻¹v). The objective Q is squared Mahalanobis distance plus ln det A in km units. Each calculation floors eigenvalues at (10⁻⁴ × combined radius)².

The solver samples Q at peak overlap at T and T ± σ. It fits a parabola to the three lowest Q values at distinct times, adding points if the fit lacks rank. The initial vertex can extend ten sample spans beyond either endpoint. A shift of at least 2.5 widths or one Q unit requires another sample. The first comparison uses the smaller width and subsequent comparisons use the fitted width. The solver bisects failed initial extrapolations and non-improving extrapolations. At the fitted minimum it recomputes Q, retaining speed from the last accepted point. With subscripts c for curvilinear and r for rectilinear, [Hall, Baars and Casali (2023), equation 16](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/References/Hall_etal_2023_A_Multistep_Probability_of_Collision_Computational_Algorithm.pdf) gives the log correction L = ln(σc/σr) + ln(vc/vr) + (Qr − Qc)/2.

For the shorter orbital period P and d = 8.304785425194114 σc (tail 10⁻¹⁶), the [pinned escalation rules](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DistributedMatlab/ProbabilityOfCollision/PcMultiStep.m#L1150-L1185) give these independent reasons to run the count.

| Reason | Condition |
|---|---|
| `extended` | min(1, 2d/P) > 0.02 |
| `offset` | min(1, (abs(Tc)+d)/P) > 0.01 |
| `inaccurate` | 1 − exp(−abs(L)) > 0.02 and max(nominal Pc, proxy) ≥ 10⁻¹⁰ |
| `usage_unconverged` | The check failed. Retain rectilinear indicators where available and attempt refinement even below the variation floor. |

The proxy is CARA's small-body high estimate (`Nc2DHiLimit`). It uses a lower bound on Q over the sphere and neglects velocity uncertainty and position–velocity correlation. It only gates the inaccuracy reason. The report marks `below_proxy?` if that gate suppresses an inaccuracy warning. This follows the pinned implementation's proxy cutoff in place of the paper's earlier scaled-Pc cutoff. The proxy never sets a tier or replaces nominal Pc. Alfano 2 triggers through Extended ≈ 0.026 and Offset ≈ 0.014 despite small variation. Over ±21,600 s its nominal 0.006222 becomes an expected count of 0.015568.

The fit evaluates the quadratic in normalized time on bisection while retaining the previous width, correcting the reversed coefficients in the pinned routine's lines 708 and 718. Outstanding refinement at level 20 gives `refinement_limit`. At most 23 overlap solves of 100 iterations each are possible. The shared Rust solver uses step halving to limit energy changes and damped iteration with a relaxed tolerance after iteration 35. CARA also detects oscillations, ramps tolerance and optimizes the energy adjustment. The [offline comparisons](test/fixtures/cara/README.md#curvilinear-usage-indicators) cover 84 inputs and all 53 published aggregate flags. The workbook digit interpretation is inferred.

### Computing the count

[Hall (2021)](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/References/Hall_2021_Expected_Collision_Rates_For_Tracked_Satellites.pdf) models independent Gaussian errors in equinoctial elements. Each time sample propagates both orbits under two-body gravity, iterates the peak overlap position and integrates the conditional inward velocity times the position density on the sphere. The model includes position–velocity correlations within each object. There is no cross-object correction or covariance repair. The method assumes bound Earth orbits. It reorients the axes for singular retrograde geometry.

The default `sphere: :adaptive` applies to both assessment and explicit windows. To reproduce the reference sum, pass `pc3d: [sphere: :lebedev_5810]` to `Conjunction.assess` or `Cdm.assess`, or append `sphere: :lebedev_5810` to `Pc3D.evaluate`. Screening uses the default. The choice affects only the spatial integral. The time search, peak-overlap solve and numerical-range cutoff are shared.

The fast path places the pole along the conditional velocity vector v. Integrating in azimuth and polar cosine u gives area element dφ du. The mean radial speed is |v|u + R nᵀβn for surface normal n and radius R, with conditional variance nᵀC′n. The kernel pairs antipodes and splits each hemisphere at

    h = (R ‖β‖F + 8 √‖C′‖F) / |v|.

Beyond h only the inward antipode contributes to eight-sigma accuracy. Inside, both signs use the Gaussian inward-speed expectation. Even a very thin grazing region matters. For uniform density D, unit speed, zero shift and small isotropic velocity deviation s, the integral is πD(1 + s²) up to exponentially small tails. Two rules can agree while missing the entire s² term.

The outer panel uses Gauss–Legendre in |u| and periodic trapezoids in φ, first 4×8, then 8×16 and if needed 12×24. The inner panel uses the same stages, reduced to 2×4, 4×8 and 6×12 for h below 0.002 because both its width and characteristic speed scale with h. The sum of absolute panel changes divided by the new total must be at most 10⁻⁶. This is a local estimate. It does not bound the final count or the time integration error.

For position precision P and relative position r, the log-density range is at most 2R‖Pr‖ + R²‖P − I tr(P)/3‖F/√2. The second term bounds half the eigenvalue spread times R². The fast path requires |v| ≥ 10⁻¹² km/s, 0 < h < 0.25 and range bound ≤ 20, extended to 40 for h < 0.002.

For harder samples with range bound ≤ 40, a second product rule resolves the grazing curve separately on each meridian. With x = R‖β‖F/|v| < 1/√5, every zero of the radial mean lies in |sin θ| ≤ x, where θ is latitude. The derivative there is at least |v|(√(1 − x²) − 2x) > 0. A bracketed Newton iteration with a bisection fallback finds the unique crossing. On either side, squared Gauss–Legendre coordinates concentrate nodes near the crossing. A periodic change of azimuth concentrates meridians towards the component of RPr perpendicular to the pole. The first two stages use 16×20 then 20×24 nodes per panel. If the relative estimate exceeds 10⁻⁶ but is at most 10⁻⁵, a final 23×28 stage tries to meet the original 10⁻⁶ target.

At exactly zero velocity, the mean R nᵀβn and the variance can still give positive inward flux. When the symmetric part of β is indefinite and nonsingular, its odd-sign eigenvector gives a pole. The zero-mean cone intersects each northern meridian at a latitude determined by the two diagonal coefficients in that plane. With β = 0, the rule grades from the density pole instead. Opposite normals share the velocity factor but retain separate densities.

For range bounds above 40, the kernel centres a cap on the position-density maximum p. With A = R²P and b = RPr, solve (A − μI)p = b for a unit vector with K = A − μI positive definite. The log-density drop to n is exactly (n − p)ᵀK(n − p)/2. The cap requires minimum eigenvalue of K at least 10 and inward mean velocity at p. These guards exclude broad ridges, the singular two-peak case and peaks facing away from the incoming flux.

A tangent basis orthonormal in K scales the azimuthal directions to the local ellipse. Along each meridian, the chord radius ρ from p gives area ρ dρ dφ. The split is at eight local widths or ρ = 1.8, whichever is smaller. The outer panel continues through the antipode at ρ = 2. The two stages integrate the cap and its complement with (14 + 8)×16 then (20 + 12)×24 nodes, charging 1,120 nodes in total.

The 5,810-point Lebedev sum handles unsupported geometry and failed estimates. The velocity-aligned rules avoid nonzero speeds below 10⁻¹² km/s. The graded meridian rule also avoids displaced thin layers (β ≠ 0 and √‖C′‖F < 0.03|v|), where unsuccessful trials were costly. At most 5,776 trial nodes precede a fixed sum, counting both antipodes. No density region is discarded. The fixed kernel processes blocks of 128 antipodal pairs, retains direct displacement in the quadratic for elongated covariances and accumulates in rule order.

`evaluated?` records entry into the integration kernel. The `sphere` map records the requested rule, sphere calls, accepted adaptive samples by path (`accepted_by_rule` splits `band`, `meridian`, `zero_speed` and `cap`), fallback counts by density, velocity or estimate, mean and maximum node counts including trials and both antipodes, tolerance and largest accepted relative estimate. A missing estimate means no sample was accepted. The separate `average_nodes` review diagnostic still uses the 5,810-point scale. An accepted sample counts the weighted area above 0.1% of peak flux, rounded to equivalent nodes. A fixed sample uses the original node count. The time average weights both by flux.

The search brackets TCA and the Coppola midpoint with separation maxima, falling back to half the shorter period on either side. The trapezoid grid starts with 101 samples over the Coppola interval, expanding toward the segment limits. For an interval exceeding 5% of the segment or relative speed below 50 m/s the grid starts across the segment to look for distant peaks. This grid heuristic only affects requested integrations. Explicit `window_s: {lo, hi}` replaces the segment with an interval straddling zero and starts with 1,000 points. Refinement bisects peak flanks, large trapezoid contributions and gaps in the active interval. Limits are 100 overlap iterations per sample, 250 refinement rounds and `max_evaluations` of 8,192 time samples, which callers can reduce. A finite grid can miss a narrow peak. Failed overlap iterations adjacent to significant flux, unresolved flux and exhausted budgets return `unconverged`. Invalid inputs to the diagnostic give `unavailable`. Neither supplies a count. When the refined grid has zero flux, all overlap solves succeeded and every effective surface Mahalanobis distance squared exceeds 1,491, the result is a converged zero with reason `below_numerical_range`. This numerical cutoff alone requires no review.

A converged `nc` counts expected inward crossings. For a single isolated encounter Pc ≈ Nc. Multiple entries can make Nc an upper bound on the probability of at least one entry. An overlap already present at the start is separate. Inspect `segment_s`, `duration_s`, `t_peak_s`, `peaks`, `edge?`, `pop_failures`, `pop_iterations`, `refinements` and `evaluations`. Times are seconds from the supplied epoch. Review covers multiple or edge peaks, counts above one, appreciable flux spanning over half the segment or reaching beyond 75% of either limit, and too few contributing sphere nodes. The [multistep procedure](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/References/Hall_etal_2023_A_Multistep_Probability_of_Collision_Computational_Algorithm.pdf) can substitute a 2D count for a sharply peaked integrand. This library keeps the warning.

**Screening** leaves this diagnostic off unless `diagnostics.pc3d` is `"triggered"` or `"always"`. The example opts into triggered assessment. The report counts evaluations, triggers, skips and usage failures. A tier difference in either direction, uncertain count or usage warning requests review. The nominal selection continues to determine `tier`, `tier_floor` and `selected_pc_lower_bound`. The variation review remains visible.

**Variation floors.** At the example 10⁻⁹ floor, two 48901/48903 updates with nominal Pc near 10⁻¹⁶⁸ and Monte Carlo estimates near 10⁻⁵ skip variation. Both trigger refinement through curvilinear Extended (0.106 and 0.073) and Offset (0.077 and 0.050), even though both high proxies are below 10⁻¹⁰. A floor can still suppress variation-specific warnings. Check `variation_skipped?` or set the floor to zero to run variation throughout.

**Avoidance** accepts `pc3d: true` for triggered review, including encounters over `max_half_width_s`, or `pc3d: [mode: :always]`. A miss-distance threshold rejects this option with `invalid_pc3d`. The baseline and verified passing endpoint use this additional gate for Pc ceilings. The bracket and reported crossing stay on nominal 2D Pc. Only a converged, isolated count within the ceiling can clear curvature-related review reasons. Covariance defects and remediation still require review. A larger count or uncertain result excludes the candidate from feasible minima.

### 3D timing and verification

Run `ERL_FLAGS='+S 1:1' mix run dev/pc3d_benchmark.exs` for both rules on 84 inputs. Each JSON row includes the node count sequence in evaluation order, fallback totals, setup, failed-trial and fixed fallback times. Failed-trial time includes setup for that trial. Lower Lebedev rules are not nested. At 1,202 and 2,702 points they missed the 0.1% published tolerance in three cases and one case respectively, with maximum relative errors of 0.86% and 0.31%. Successive differences are unreliable near grazing. Even the fixed rule's relative error on the uniform-density example at s = 10⁻⁴ changes from −1.10 × 10⁻⁴ for axial velocity to −1.09 × 10⁻⁵ for diagonal velocity.

On all 84 inputs, including seven rejected covariance pairs, the reference mode reproduced the previous numerical results exactly. Status, reason, review flags and time evaluation and refinement counts agreed across modes. Every converged pair met

    |Nc_adaptive − Nc_fixed| ≤ 10⁻¹⁵ + 5 × 10⁻⁴ |Nc_fixed|.

The largest observed relative difference was 4.78 × 10⁻⁵ or less. All 65 published counts remained within 0.1%. Resolving grazing moves 25994/37558 from 0.0211904104 to 0.0211907226, just above the published 95% lower bound of 0.0211904395. Three estimates remain outside their intervals. The pinned [reference comparisons](test/fixtures/cara/README.md#expected-collision-counts) record the four fixed-rule exceptions.

A replay of all 20,789 calls reproduced every previous adaptive acceptance. An independent check selected 62 newly accepted samples above 2.54 × 10⁻⁶ of each encounter’s peak rate, including guard edges and large discrepancies. The check used dense azimuth-shifted products in signed polar cosine and composite panels in cosine around stationary cones. Maximum relative differences by path were as follows.

| Path | Samples | Adaptive vs dense | Fixed vs dense |
|---|---:|---:|---:|
| Band | 4 | 7.01 × 10⁻¹² | 2.91 × 10⁻⁵ |
| Meridian | 15 | 1.11 × 10⁻⁷ | 3.13 × 10⁻⁵ |
| Zero speed | 14 | 1.29 × 10⁻⁷ | 3.58 × 10⁻⁴ |
| Cap | 29 | 7.94 × 10⁻⁷ | 3.03 × 10⁻⁷ |

These are empirical checks. The adaptive estimate does not guarantee improvement over the fixed rule on every sample.

Eight concentrated samples from spreadsheet 5 retained the fixed rule. Its largest relative difference from the dense integral was 3.87% at a rate only 2.78 × 10⁻⁶ of peak. At the peak the difference was 9.1 × 10⁻⁷. The fixed sum is a reproducible comparison for the integrated count, with limited resolution at individual sharp peaks.

| Inputs | Sphere calls | Band | Meridian | Zero speed | Cap | Density fallback | Velocity fallback | Estimate fallback | Mean / p99 / max nodes |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 53 workbook | 7,834 | 7,772 | 10 | 0 | 0 | 31 | 2 | 19 | 766 / 1,792 / 7,602 |
| 12 Alfano spreadsheets | 11,258 | 0 | 1,203 | 666 | 1,227 | 6,501 | 1,037 | 624 | 4,823 / 9,010 / 9,010 |
| 84 combined | 20,789 | 7,895 | 1,353 | 666 | 1,396 | 7,498 | 1,250 | 731 | 3,287 / 7,410 / 9,010 |

The previous adaptive rule accepted 7,798 calls. Of 10,184 former density fallbacks, 1,772 now pass. Of 2,787 former velocity fallbacks, 1,740 now pass. The cap accepted 1,396 of 1,867 trials above the range bound of 40. The other 7,144 high-range samples went directly to the reference sum. Failed trials increase the worst node count.

On an M1 Pro with Rust 1.100, each cell gives median / nearest-rank p99 in µs over inputs after taking the median of three fresh single-scheduler VMs per input. The comparison uses the previous and current adaptive defaults. Total includes native dispatch and time refinement. POP includes Kepler propagation. Setup includes routing and frame construction.

| Inputs | Previous total | Current total | Previous POP | Current POP | Previous sphere | Current sphere | Previous setup | Current setup |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 53 workbook | 1,521 / 8,993 | 1,511 / 9,052 | 390 / 851 | 361 / 772 | 1,045 / 8,220 | 1,069 / 8,258 | 7 / 9 | 6 / 11 |
| 12 Alfano | 112,483 / 273,893 | 89,296 / 163,551 | 2,799 / 15,740 | 2,609 / 14,696 | 109,353 / 268,550 | 87,024 / 160,286 | 21 / 43 | 239 / 477 |
| 84 combined | 2,055 / 273,893 | 2,136 / 163,551 | 401 / 15,740 | 368 / 14,696 | 1,686 / 268,550 | 1,751 / 160,286 | 7 / 43 | 6 / 477 |

Combined p99 fell 40%. Alfano spreadsheet 7 fell from 273.9 to 161.3 ms, including 12.5 ms on 170 unsuccessful trials and 45.5 ms on 255 fixed sums. Spreadsheet 12 fell from 156.7 to 116.6 ms. The new slowest input is spreadsheet 10, down from 180.1 to 163.6 ms with 262 cap acceptances and 1.48 ms on 43 failed trials. Cap overhead outweighed savings on spreadsheet 5 (17.1 to 18.0 ms, 42 accepted and 39 failed). The combined median increased 3.9%.

Workbook sphere time rose 2.3% at the median, similar to the 2.5% median change across the 46 workbook inputs whose routes stayed the same. To isolate the new routes, a separate replay alternated the fixed sum and adaptive integration on the same 107 changed samples, excluding POP. Summing per-sample medians over 31 repetitions, the 97 narrow bands took 1.32 ms versus 1.74 ms fixed and the ten meridian samples took 0.95 ms versus 1.33 ms fixed.

The [screening benchmark](dev/screening_benchmark.exs) includes generation, assessment and framed output. Use a fresh path per run, matching the worker count to the scheduler count. The separate `latency` stage times individual assessments after decoding on one scheduler and reports the slowest update and its identifier.

```sh
ERL_FLAGS='+S 1:1' mix run dev/screening_benchmark.exs screen 10000 mixed /tmp/mixed-one 524288 1
ERL_FLAGS='+S 4:4' mix run dev/screening_benchmark.exs screen 10000 single /tmp/single-four 524288 4
ERL_FLAGS='+S 1:1' mix run dev/screening_benchmark.exs latency 10000 mixed
```

The table gives median elapsed µs per update across three fresh VMs.

| Input | Updates | Workers | Previous | Current |
|---|---:|---:|---:|---:|
| Mixed | 1,000 | 1 | 2,881 | 2,793 |
| Mixed | 1,000 | 4 | 847 | 826 |
| Single | 1,000 | 1 | 2,451 | 2,462 |
| Single | 1,000 | 4 | 784 | 771 |
| Mixed | 10,000 | 1 | 2,929 | 2,798 |
| Mixed | 10,000 | 4 | 824 | 799 |
| Single | 10,000 | 1 | 2,479 | 2,445 |
| Single | 10,000 | 4 | 739 | 742 |

Over 10,000 individual assessments, the largest observed latency went from 11.86 to 11.85 ms on mixed inputs and 12.23 to 11.55 ms on the repeated geometry. These maxima include VM scheduling effects.

Across the mixed and repeated single-geometry sets, all 22,000 updates retained their nominal tier, tier floor, selected probability lower bound, 3D tier, tier-difference flag and review decisions. The nearest count was 95.9 comparison tolerances from a tier boundary. One and four workers gave identical report digests within each implementation. The changed diagnostics and counts change report identities across implementations. Separate radius-sensitivity and avoidance tests cover tier crossings, clearance and rejection.

Six of 65 references have multiple maxima above the flux cutoff, all Alfano cases. The benchmark reports the minimum between each pair divided by the lower summit in `valleys`. In time order these ratios were 4.46 × 10⁻¹⁵⁹ (case 1), 0 (2), 0.69293 (9), 0.64900 (10), 0.28664 and 0.95248 (11), and 0.18220, 0.99992375 and 0.99999995 (12). A 1% dip separates the two tiny ripples from the other dips of at least 4.75%. For review we merge shallower maxima, retaining the taller summit and checking the full valley to the next maximum. Only case 12 changes, from four peaks to three. All six still require review. Integration uses the original maxima.

Run `ERL_FLAGS='+S 1:1' mix run dev/pc3d_benchmark.exs usage` for 31 timed native calls per input after warm-up. Across 84 per-input medians, median / nearest-rank p99 were 21.1 / 52.9 µs including dispatch, 4 / 18 peak-overlap solves, 12.5 / 54 iterations and level 1 / 15.

## Triage received CDMs

`Orbital.Conjunction.Screening` produces a `conjunction_screening_report.v4` from a caller-owned collection of KVN and XML messages. The report covers the supplied messages. Operators can inspect each event's update history, the highest selected probability of collision (Pc), and the classification of its latest update. [NASA CARA risk assessment](https://www.nasa.gov/cara/step-2-close-approach-risk-assessment/)

Screening defaults to `cdm_profile: :strict`. To opt in for the whole collection, pass `cdm_profile: :producer` to both `run/3` and `replay/4`. The v4 lock binds this choice. Each decoded member, including duplicates and conflicts, records its own `deviations`. Follow an update’s `member` to that list. Affected updates carry the informational `producer_deviation` flag. The flag alone leaves quality, review and risk tier unchanged. Fit span, residual and RMS checks cite the supplied token, interpretation and line in `inputs.source_deviation`. A placeholder gives `not_evaluated`, while a recovered percentage is compared with the configured threshold.

```elixir
alias Orbital.Conjunction.Screening
{:ok, policy} = Screening.Policy.parse(policy_map)
opts = [source: "operator archive", version: "1", analysis_epoch: epoch]
{:ok, %{report: report, lock: lock}} = Screening.run([{"pass-01.cdm", bytes}], policy, opts)
{:ok, _validation} = Screening.ReportSpec.validate(report)
{:ok, _verified} = Screening.replay([{"pass-01.cdm", bytes}], policy, opts, lock)
```

### Large collections and replay

Pass a one-pass enumerable of `{relative_name, bytes}` pairs in any order. Each pair holds one KVN or XML CDM. Names follow the dataset manifest rules and must be unique after NFC normalization. Use a fresh destination under an existing directory. Reserve the name for the duration of the operation. On POSIX, the final rename can replace an empty directory created concurrently.

```elixir
input = fn -> Stream.map(paths, fn {name, path} -> {name, File.read!(path)} end) end
opts = [source: "archive", analysis_epoch: epoch, workers: 4]
{:ok, %{report: metadata, lock: lock}} = Screening.run_to(input.(), policy, opts, "screen")
:ok = Screening.verify("screen")
summary = Screening.rows("screen", "events") |> Enum.take(1)
{:ok, _} = Screening.replay_to(input.(), policy, opts, lock, "replayed")
```

`run_to/4` writes a staging directory and renames it on success. Give `replay_to/5` a fresh enumerable. Replay checks policy, Earth orientation and other selection settings before consuming input. It checks the manifest after member accounting and checks the complete lock before publishing. A selection mismatch takes precedence over changed member bytes. Keep the lock separately as a trusted reference. `verify/1` checks internal consistency, including the manifest, duplicate and conflict decisions, assessment evidence, policy, counts, grouping, order, summaries and digests. A verification failure returns `{:error, {:invalid_screening_report, stage}}` where the stage is `:metadata`, `:ledger`, `:updates`, `:events`, `:digest` or `:streams`. Replay checks the original bytes and reruns the numerical assessment. The lazy readers assume a verified, unchanged directory. `Screening.materialize/1` assembles the nested v4 map for small reports. It and the in-memory `run/3` and `replay/4` retain the result in memory.

The `framed_ndjson.v1` directory has four files. Each record is canonical JSON followed by one LF.

| File | Contents |
| --- | --- |
| `metadata.json` | One object with the transport name, v4 fields excluding arrays of rows, dataset descriptor excluding members, and a `streams` map of row counts, byte counts and SHA-256 digests including line endings |
| `ledger.ndjson` | One member per name in ascending order, with `sha256` and `byte_count` from the manifest |
| `events.ndjson` | Event summaries in ascending `event_id` order, without the nested updates |
| `updates.ndjson` | Accepted updates with verbatim comments, in event order and then creation time, message ID and member name order |

Use `Screening.rows(path, section)` with `"ledger"`, `"events"` or `"updates"`. Each event consumes the next `update_count` rows from the updates stream. The report hash covers the canonical v4 document including the reconstructed manifest and nested histories, excluding `report_sha256`. Transport settings do not affect the lock.

Directory builds and verification use disk proportional to collection size. Private scratch defaults to the destination parent for builds and the system temporary directory for verification. Set `work_dir:` to an existing directory to override it. Scratch is removed on return or exception. The external sorter uses a 524,288-byte run target (`sort_bytes:`) and merges up to eight files at once. This target excludes VM, term decoding and I/O buffers. With fixed settings, resident storage is independent of row count, even for one event or one repeated message ID. Allow for the largest member, row and input chunk, plus caller-owned input, policy, Earth orientation and assumed covariance data. The default of one worker avoids startup and copying costs for small inputs and callers that already parallelize across reports. With `workers: w` greater than one, each persistent worker gets one copy of the assessment settings, including the Earth orientation timeline. At most `4 * w + 1` jobs can be outstanding, counting completed rows awaiting ordered emission. The XML fold stays sequential and uses the same pool for assessment.

For a combined XML document, pass `{:ndm, File.stream!(path, 65_536)}`. The sequential fold accepts only CDM members. Member names are 1-based ordinals padded to 20 digits. A member's logical bytes are the canonical JSON of its decoded model, excluding absolute line numbers from deviation identity. The ledger retains those line numbers. A CDM parse error instead uses the canonical array `["rejected", name, error]`. The dataset provenance binds the entire original document as `ndm_sha256` and `ndm_byte_count`, including envelope comments and formatting. Malformed XML or an invalid envelope fails the whole operation. A member validation error produces a rejected row and parsing continues at the next member.

### Screening policy and evidence

The [example policy](test/fixtures/example_screening_policy.json) declares inclusive high and elevated Pc thresholds, the metric to compare, a log₁₀ discrepancy tolerance, a TCA grouping tolerance in seconds, an ordered radius-source list and a mapping from exact originator names to convention profiles. Optional fields set minimum accepted residuals (%), maximum weighted RMS by object type, and escalation to high when the reported miss (m) is within the resolved radius (m). The example's 10⁻⁴ and 10⁻⁷ thresholds are mission choices. The SDS handbook prints powers as “e^-4” and “e^-7” in its reportability table. The example uses decimal powers of ten. [NASA handbook](https://ntrs.nasa.gov/citations/20230002470) · [Spaceflight Safety Handbook, Annexes A and C](https://www.space-track.org/documents/SFS_Handbook_For_Operators_V1.7.pdf)

Each originator has its own event series. An explicit conjunction identifier takes precedence. Otherwise, messages for the same unordered pair of catalog names and object designators are sorted by TCA and clustered within the policy tolerance of the earliest TCA in each cluster. A fallback event ID identifies the cluster in this collection. Adding an earlier TCA can change its anchor and ID on a later run. Select a tolerance that accommodates prediction drift and separates repeated encounters for the orbit regime. Overlapping explicit and inferred identities, close cluster boundaries and explicit identifiers shared across different pairs require review. Updates are ordered by creation instant, then message identifier and member name. Times ending in `_tai_s` use TAI seconds since J2000. Each update retains both objects in wire order. The `reported` map uses CCSDS field names and units (relative position in m, relative speed in m/s). Draft percentile Pc values remain paired with their percentiles. [CCSDS draft CDM](https://ccsds.org/wp-content/uploads/gravity_forms/9-6f599803174a64f5da08b9814720b5c4/2025/02/508x0p11.pdf)

The radius sources are `caller_combined` (supply `caller_combined_m`), `cara_relative_hbr`, `ccsds_hbr_pair`, `operator_hbr_pair`, and `exclusion_radius_pair`. Each pair requires two values from the same source. The first complete policy choice wins. Other available candidates remain visible. SDS operator radius zero means unspecified. A CARA combined HBR comment immediately before OBJECT1 is stored by the KVN reader in that object's metadata comments. The report records the decoded block, matched text and value. Recognized scale factors and density-consider-parameter (DCP) values are recorded as delivered. The independent Pc uses the delivered covariance. Radius differences, method, frame transformation and remediation can all contribute to a reported/recomputed Pc discrepancy. [SDS field example](https://www.space-track.org/documents/New_CDM_format_HTML_example_NearEarth.html) · [CARA fixture provenance](test/fixtures/cara/README.md)

Each update records its data-quality checks and their inputs. By default, null position covariance and, for the mapped SDS/CARA profiles, three diagonal entries each within ±2% of (10 × 6,378,137 m)² suppress recomputation. CARA describes the default position dispersion as ten Earth radii. This band covers both mean and equatorial radius conventions. The same profiles compare time since last observation at TCA with the OD fit duration. Missing evidence stays visible. Passing these checks covers only the evaluated subset of CARA Appendix P. The report counts the latest quality status of each event. Missing inputs yield `insufficient_evidence`. Failed quality checks, ambiguous grouping, Pc disagreement, malformed or conflicting comment evidence, recomputation errors and an indeterminate tier require review. Differences among available radii, non-unity scale factors and non-positive-definite covariance or its remediation are informational. A known high Pc can coexist with a review flag. For `max_of_both`, a known high input establishes high risk even if its counterpart is missing. Incomplete inputs that could change the tier give `indeterminate`. The latest `tier_floor` records the tier supported by the available Pc, and each update retains `selected_pc_lower_bound` when only part of the selected metric is known. Both projected sigmas and miss coordinates are in km. A signed log₁₀ change is defined only for two positive values.

Supply `earth_orientation:` with physical IERS parameters at the relevant instant or a dataset-backed IERS timeline covering the TCA range for ITRF inputs. The replay lock binds the exact member bytes and names, policy, analysis epoch, reference data and report digest. Byte-identical messages with the same originator/message ID use the lowest member name as representative. A conflicting message key excludes all its members. By default the report includes errors for rejected members. Use `on_member_error: :fail` to return `{:error, {:member_errors, %{counts: counts, sample: sample}}}` on any rejection or conflict. Counts cover every status. The sample contains the first 64 error rows in name order. Duplicate paths and invalid collection envelopes fail the entire run.

### Radius sensitivity

Add either or both of these optional fields to the screening policy. Replay binds the complete policy. Omitting both preserves the original v4 report and lock.

```json
{
  "radius_sensitivity": {"pc3d": "when_evaluated"},
  "orbit_quality": {
    "edition": "cara_rev2",
    "checks": {
      "geopotential_order": "warn",
      "ballistic_coefficient": "fail",
      "srp_coefficient": "not_applicable",
      "od_span_bounds": "warn"
    }
  }
}
```

The update's `radius.source` and `radius.m` identify the selected value. `radius.candidates_m` retains all complete sources, including equal values and sources outside the preference list. `radius.sensitivity.alternatives` groups the other values by exact radius, with sorted `sources`. If no policy source matches, all complete values become alternatives. Each row gives the recomputed 2-D `pc` and `remediated?` or an error, plus the selection outputs and `tier_crossing`. The producer's reported Pc stays fixed. With the reported metric only miss-distance escalation can change the declared tier.

The sweep shares the state transformation, covariance projection and eigensystem. Each radius gets its own covariance floor and encounter interval. Maximum probability, offset variation, the known-covariance bound and the assumption review decision remain specific to the selection. Use `pc3d: "off"` inside `radius_sensitivity` for a 2-D sweep. With `"when_evaluated"`, alternative rows include a `pc3d` result or a skip reason. Only a selected native integration enables further integrations. Each uses the same prepared inputs with its own radius and interval. The trigger is evaluated once, so this comparison is conditional on the selected assessment.

The sensitivity map lists affected sources in `tier_crossings` for the declared tier and `pc3d_tier_crossings` for converged expected collision counts (Nc) compared against the selected Nc using the Pc thresholds. A crossing requires two different determinate tiers. Either list being nonempty sets `radius_tier_sensitive` and requests review. The original tier stands.

### Orbit-quality checks

Select one or more checks. Each applies to the `cara` and `sds_annex_c` profiles in the originator mapping. Unmapped producers and objects with `EPHEMERIS_NAME` other than `NONE` are not applicable. Each selected key specifies how missing evidence affects that object. `warn` yields `not_evaluated` and insufficient evidence, `fail` yields a failure requiring review, and `not_applicable` is neutral. Failure takes precedence. Inspect each object's `checks` for reasons and limits, `object_type` for the class and `orbit_quality_inputs` for the shared values and producer deviation citations. Missing radius or covariance does not suppress these checks.

The edition is [NASA-SP-20205011318/REV2-VOL2, August 2026, Appendix P §§P.3–P.4 and P.11, pp. 128–129](https://www.nasa.gov/wp-content/uploads/2026/08/ca-handbook-volume2-nasa-sp-20205011318-rev2-vol2.pdf#page=136). The [reference implementation and example CDM](https://github.com/nasa/CARA_Analysis_Tools/tree/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DistributedMatlab/ODQualityAssessment) supply conventions for ambiguous edges. The [original ODQA test input](test/fixtures/cara/odqa.kvn) comes from `UnitTests/InputFiles/ODQATestCaseCDM.txt` under the [same licence and attribution as the other examples](test/fixtures/cara/README.md).

* **Geopotential order** uses the smaller of degree D and order O in `GRAVITY_MODEL`, such as `36D 36O`. Unparseable models are missing evidence. Table P-1 has the same limits for all object types. Perigee intervals include their lower bound. Below zero is outside the table. For eccentricity ≤ 0.25 the minimum is 36 below 900 km and 24 up to 2000 km. Above 0.25 the minimum is 36 below 500 km, 24 below 1000 km and 18 below 2000 km. Equality at 0.25 uses the lower band to resolve overlapping reference rows. From 2000 km the minimum is 12, then 8 from 10000 km with no upper cutoff. Rev 2 resolves the overlapping final row in Rev 1.
* **Ballistic and SRP coefficients** use the magnitudes of `CD_AREA_OVER_MASS` and `CR_AREA_OVER_MASS` in m²/kg and retain signed inputs. Both require `SEDR` (W/kg) and `OBJECT_TYPE`. Table P-2 gives inclusive limits from 0.001 to 0.1 for PAYLOAD and to 0.2 for ROCKET BODY. DEBRIS and, by convention, UNKNOWN have maxima of 10 for drag and 1 for SRP. OTHER or absent type gives missing evidence. Rev 2 uses 10 in both drag bands, superseding Rev 1's 1 and differing from the reference code's 1 in the low positive band. In the zero bin the reference convention requires zero drag coefficient. These checks assess plausibility only.
* **OD span bounds** compare `ACTUAL_OD_SPAN` in days with Table P-3. Both endpoints pass, following the handbook wording where the reference code uses strict inequalities. Bins use absolute `SEDR` with inclusive upper edges. The zero bin extends through 10⁻⁷ W/kg. In that bin, and through 0.0006 W/kg for eccentricity > 0.25, the lower bound is 14 days and the upper bound follows Figure P-4 using the reference fit `clamp(0.0098 × period_min + 14.009, 14, 30)`. The remaining low positive band uses 3.5–18 days. Above 0.0006 W/kg the table depends only on dissipation rate.

Where needed, elements are osculating values from each inertial TCA state using μ = 398600.4418 km³/s² and Earth radius 6378.137 km. The calculation ignores optional CDM apsis fields. An unresolved frame, degenerate orbit or eccentricity ≥ 1 leaves state-dependent evidence unavailable for that object.

### Covariance realism

Each object records `covariance.source` as `supplied`, `unavailable` or `assumed`. To use an assumption, evaluate the catalog policy at the CDM's TCA and pass the resulting `{:assumed, evidence}` to screening. Index 0 selects OBJECT1 and index 1 selects OBJECT2. For example, `assumed_covariance: %{{"pass-01.cdm", 1} => evaluated}` supplies the secondary's RTN position covariance in km². The member must be the accepted representative, and the wire covariance must be absent or a recognized default. Replay binds the complete injected evidence, including the query epoch and model digest.

The bundled GP rule uses daily RTN RMS against precise orbits for two low-altitude satellites during low solar activity. Population averages include along-track bias and give limited information about individual objects and distribution tails. Each assumed update retains its original quality checks, nominal Pc and common-scale maximum as a sensitivity measure. Hall variation requires velocity covariance and reports a skip for these position-only inputs. [Catalog rules and calibration coverage](../orbital_orbit_data/README.md#calibrated-gp-covariance)

With one supplied covariance, the density of the sum of independent Gaussian errors is bounded by the supplied Gaussian's peak density in the encounter plane. Multiplying by the disc area gives an upper bound `min(1, r²/(2 σ₁ σ₂))` independent of the assumed object's error scale. The report carries the bound when the supplied projection is sufficiently conditioned and requires no remediation. A bound strictly below the elevated threshold clears the assumption-specific review reason. The event still reflects every independent quality or review finding. Two assumed objects give `no_supplied_covariance`.

The optional policy block `diagnostics` sets `max_probability` to `always` (default) or `decision_relevant`, and `variation_pc_floor` to a probability (default zero). The example chooses a floor of 10⁻⁹. Common-scale maximization can be skipped when an upper bound over all scales lies below the elevated threshold. Assumed updates always evaluate the maximum. Variation can be skipped when the recomputed nominal Pc is below the configured floor. This choice can suppress a variation-based review finding. Skips retain their reason and decision threshold or bound, and the report counts them separately.

### Throughput and report size

The [benchmark](dev/screening_benchmark.exs) cycles the workbook in producer mode and displaces alternate secondaries by 1,000 km along the input X axis. Use `single` in place of `mixed` to repeat one geometry. Each stage runs in a fresh VM. Supply a new output path and use the same path for all four stages. The last two arguments are the sort budget in bytes and worker count. Screen and replay include lazy generation. Generate measures that work independently.

```sh
export ERL_FLAGS='+S 4:4'
for stage in generate screen verify replay; do
  /usr/bin/time -l mix run dev/screening_benchmark.exs "$stage" 100000 mixed /tmp/screen 524288 4
done
```

On a local four-scheduler VM with four assessment workers, each cell below gives **µs per update / peak RSS in MiB** for a separate process. The 10,000-update results are medians of three runs. Each 100,000-update configuration ran once, processing 910 MB of input into 758 MB of report files. Verification reads the directory and rebuilds the logical report digest. Replay checks the lock against a fresh input stream. Both sort targets gave identical locks at each size.

| Updates | Sort target | Generate | Screen | Verify | Replay | Screen user/real |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 10,000 | 512 KiB | 51 / 102 | 1,067 / 137 | 343 / 124 | 1,061 / 138 | 3.63 |
| 100,000 | 512 KiB | 52 / 104 | 1,068 / 139 | 362 / 125 | 1,071 / 134 | 3.73 |
| 10,000 | 64 KiB | 51 / 104 | 1,074 / 132 | 362 / 112 | 1,075 / 131 | 3.62 |
| 100,000 | 64 KiB | 52 / 104 | 1,086 / 131 | 373 / 110 | 1,089 / 132 | 3.70 |

For a build-only comparison, use the `prebuilt` stage with a fresh path. It holds the input list in memory and excludes generation from the timer. These untraced medians use three fresh VMs per case, the same list of 10,000 inputs for each pair and no separate verification pass. The previous resident implementation used one worker at either scheduler count. CPU use is process user time divided by elapsed time, including VM startup.

| Workload | Schedulers | Framed workers | Resident µs/update | Framed µs/update | Resident user/real | Framed user/real |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Mixed | 1 | 1 | 4,129 | 3,841 | 0.97 | 0.98 |
| Single | 1 | 1 | 6,055 | 5,987 | 0.97 | 0.98 |
| Mixed | 4 | 4 | 4,045 | 1,055 | 1.00 | 3.48 |

In nine warmed alternating batches on one scheduler, the median time for a single in-memory update with assumed covariance went from 908 to 915 µs (within the observed 881–959 µs range). With supplied covariance it went from 2,052 to 2,044 µs. The 53-message workbook went from 94.49 to 92.63 ms. Standalone producer decode went from 317 to 305 µs/message after reducing repeated KVN padding scans.

Before blocking the sphere sum, selective call-time tracing on 1,000 updates identified three-dimensional assessment as the largest cost. The table gives exclusive µs/update for selected functions on one scheduler. Tracing and garbage collection affect attribution. The framed engine encodes rows during preparation and hashes them again in final report order. The previous digest pass encoded the entire report.

| Stage | Resident mixed | Framed mixed | Resident single | Framed single |
| --- | ---: | ---: | ---: | ---: |
| Decode | 411 | 194 | 416 | 192 |
| Assessment adapter | 167 | 118 | 163 | 122 |
| Nominal assessment | 25 | 11 | 27 | 14 |
| Common-scale maximum | 66 | 48 | 86 | 82 |
| Offset variation | 259 | 176 | 507 | 450 |
| Three-dimensional assessment | 3,064 | 2,931 | 4,723 | 4,603 |
| Row encoding, counts and compact fields | — | 62 | — | 66 |
| Buffered payload write | — | 1 | — | 1 |
| External sorting | — | 18 | — | 18 |
| Grouping | 12 | 7 | 8 | 6 |
| Final emission and digest | 62 | 26 | 148 | 23 |

An isolated heap experiment on an earlier framed build reduced VM garbage collections from 26,359 to 4,108 over 1,000 mixed updates and cut time from 4,338 to 3,766 µs/update. Releasing each update let the process heap shrink below the working set of the diagnostics. Disk builds temporarily raise the process minimum to at least 131,072 words and restore the caller's setting on exit. This experiment does not establish the cause of earlier fluctuations in resident digest time.

In nine alternating same-process trials, constructing and propagating the three STM rows took 142.4 ms per 10,000 Kepler calls, down from 181.8 ms before replacing the indexed row loops. Integrating the ordinary disc rule took 103.4 ms per 5,000 calls, down from 125.8 ms before replacing the closure-based reduction.

The following medians summarize three diagnostic benchmark processes on the 53 decoded workbook CDMs. Calls per CDM were identical before and after. Kepler.at ran 52.19 times, Encounter.project and Disc.probability each ran 27.09 times during variation profiling. Sampling remained at 28 probabilities per encounter at the median and 143 at p99. [Diagnostic benchmark](dev/diagnostics_benchmark.exs)

| Diagnostic measurement | Previous | Optimized |
|---|---:|---:|
| Kepler.at, µs/CDM | 712 | 309 |
| Encounter.project, µs/CDM | 59 | 128 |
| Disc.probability, µs/CDM | 334 | 233 |
| Variation median, µs | 1,257 | 928 |
| Variation p99, µs | 7,132 | 4,495 |

Tracing attributed more time to encounter projection after extracting the shared plane-basis helper. A separate untraced comparison of 100,000 identical projections in alternating order took 115.3 ms before and 113.7 ms after (nine-trial medians). The measured projection change depends on workload and measurement method.

## Avoidance maneuver trade

For one short Earth encounter, compare the cost of a single impulse at different times and directions. Start with the [runnable LEO example](dev/avoidance_fixture.exs). From this package run `mix run -r dev/avoidance_fixture.exs -e 'IO.inspect Orbital.Conjunction.Avoidance.run(AvoidanceFixture.input())'`.

```elixir
alias Orbital.Conjunction.Avoidance
alias Orbital.Astro.Propagators.Numerical.{Gravity, DOP853}

input = %{
  scenario: scenario, primary_covariance: {:inertial, primary_matrix},
  forces: [{Gravity, [degree: 2]}], integrator: {DOP853, [max_step_s: 120]},
  secondary: secondary_at_tca, secondary_covariance: {:rtn, secondary_matrix},
  reference_s: 6000, window_s: {5980, 6020}, radius_km: 0.010,
  threshold: {:pc, 1.0e-5}, burns_s: [300, 3100],
  directions: [{0, 1, 0}, {0, -1, 0}], grid_m_s: [0.001, 0.01, 0.1, 0.5],
  gates: {0.00001, 0.02, 0.00001, 0.01}, isp_s: 300, thrust_n: 1,
  earliest_s: 60, blackouts_s: [{1200, 1300}], impact_s: [7000]
}
{:ok, report} = Avoidance.run(input)
{:ok, _} = Avoidance.ReportSpec.validate(report)
report["epochs"]
```

Use a maneuver-free primary Scenario covering the study with positive dry mass and available propellant in kg. Supply the numerical force list and optional DOP853 settings (default maximum step 120 s, retained step limit 65,536). Both states use one inertial frame and time scale. Times ending in `_s` here are elapsed seconds from the primary start. The secondary epoch gives the reference time. Choose a short window containing a single minimum, with separation decreasing at the left and increasing at the right. The window must follow every burn and end by the first impact epoch. Both the unburned and maneuvered closest approaches are refined inside it. The secondary follows two-body dynamics across this window. Independent symmetric positive semidefinite 6×6 covariances use km and km/s, tagged `:inertial` or quasi-inertial `:rtn`. Alternatively supply `{:factor, g}` with a square inertial factor such that P = ggᵀ. No process noise is added.

Replace the secondary and its covariance with `cdm: decoded` to take OBJECT2 and the radius from a decoded message. Supply `frame_provider:` for ITRF and optionally override `radius_km`. With a supplied scenario, its propagated primary and covariance take precedence. `inputs.scenario_minus_cdm` records the position and velocity differences from OBJECT1 at the reference epoch in km and km/s. For a CDM alone, replace the scenario, primary covariance and forces with `spacecraft:` and `duration_s:`. The primary state goes back by two-body Kepler propagation, then forward with a variational integration. The covariance factor is pulled back through the transition matrix. Round-trip tolerances are 0.1 m, 0.1 mm/s and 10⁻⁶ relative per factor row with a 10⁻¹² row-norm floor. The report marks this deterministic assumption as `two_body`. It cannot reconstruct past drag, maneuvers or estimation noise.

### Interpreting the trade

Use increasing burn times and strictly increasing positive magnitudes in m/s. RTN unit directions default to both signs of all three axes. Oblique rays are allowed. Command cutoff and closed blackout intervals apply to the burn. The optional Gates tuple gives fixed longitudinal error (m/s), fractional magnitude error, fixed transverse error per axis (m/s) and pointing error (rad), all one sigma, default zero. No maneuver has zero execution error. Set either an inclusive Pc ceiling or `{:miss_km, distance}` for an inclusive miss floor. Thresholds are mission choices.

One dense nominal arc supplies the position response Φᵣᵥ from each burn to closest approach by a pivoted right solve. The linear surface holds relative velocity fixed and projects the displaced miss and combined covariance, including the fixed and squared-magnitude execution terms, into the encounter plane. See [Gonzalo, Colombo and Di Lizia](https://arxiv.org/abs/2012.12651) for the linear geometry. The surface includes magnitudes above the propellant limit for comparison. The first sampled feasible crossing within the fuel budget seeds a numerical bracket. When the linear grid misses, the highest affordable sample is checked directly. The numerical trials restart at the nominal burn state and propagate the actual RTN impulse with mass loss, state derivatives and three burn partials. Both covariances are evaluated at the shifted minimum. Trial arcs stop at the end of the encounter window. Only the selected endpoint coasts onward with its remaining mass, using state-only propagation to the latest requested observation or catalog sample. Brackets expand and bisect until the fail/pass spacing is at most 0.1% or 10⁻⁸ m/s. The default limits are 100,000 grid points overall (`max_samples`) and 32 direct trials per ray (`max_trials`). Nonmonotone Pc can hide narrower feasible intervals between samples. The reported cost applies to the verified crossing among the supplied rays.

| Frontier status | Meaning |
|---|---|
| already_clear | The unburned case meets the threshold. |
| lower_bound_feasible | The first positive grid magnitude passes directly. |
| feasible | Direct propagation verifies the failing and passing endpoints. |
| excluded | A command cutoff or blackout blocks the impulse. |
| infeasible | The highest affordable sample failed directly (`domain_exhausted`), or the fuel budget limited or excluded the search (`propellant_limit`). This applies to the sampled search and cannot exclude an unsampled feasible interval. |
| unresolved | A numerical failure, missing interior closest approach or trial budget prevented verification. |
| review | The threshold comparison passes, but Pc validity evidence requires review. |

Each epoch reports the least verified cost and a separate `clear_minimum` among candidates screened without hits or gaps. With no catalog the latter is null. A passing endpoint retains Pc, maximum Pc, dilution, Coppola bounds and [Hall variation](https://ntrs.nasa.gov/citations/20190028900). Review applies to non-positive-definite or remediated covariances, unavailable variation including underflow, V above 0.8, or half-width beyond `max_half_width_s` (default 10 s, near the upper end of Hall's central calibration range). This guard cannot prove short-encounter accuracy. Miss-based selection retains these reasons without gating on Pc. Report digests bind the serialized seeds, choices, catalog and result. Force descriptions identify the dynamics. Keep the original inputs for reproduction.

Impact rows compare numerical trajectories at the same instant. Signed in-plane phase is atan2 of transverse and radial position in the unburned frame. The local timing equivalent −Δu/n approximates along-track timing near a circular orbit. It does not predict the next pass. The rows also give Cartesian RTN offsets in km and osculating semimajor-axis change. Propellant follows the rocket equation. Optional thrust in N enables an equal-Δv, constant-thrust rotating-RTN replay centred on the impulse. Compare its Pc to `impulsive_clean_pc` with the same initial uncertainty and no execution noise. Duration, period fraction and window conflicts are diagnostic only. A burn extending outside the usable coast is unavailable. Selection and screening always use the impulse.

### Screening a supplied catalog

Use independent objects, excluding the original pair. The catalog epochs must use the scenario time scale. Direct use of SGP4 Batch requires a UTC scenario and absolute UTC Epoch values. For other scales the caller must align the grid epochs before handing off the states.

```elixir
frame = scenario.initial_state.frame
{:ok, tile} = Orbital.Sgp4.Batch.propagate(models, epochs, frame: frame, policy: eop)
catalog = Map.merge(tile, %{ids: ids, epochs: epochs, frame: frame, radius_km: 2.0})
{:ok, screened} = Avoidance.run(Map.put(input, :catalog, catalog))
```

For an explicit [identity selection](../orbital_orbit_data/README.md#cross-provider-identity-links),
prepare the grid and propagate the selected block in its returned order. Preserve
the tile's status and breaks. The optional `selection` map has string keys and values.
Avoidance records its canonical digest as `selection_sha256` alongside the grid
digest. Without the map the report shape is unchanged. The caller owns the
crosswalk and the decision to exclude any object.

```elixir
alias Orbital.Sgp4.Batch
{:ok, selected} = Orbital.OrbitData.Catalog.Links.screening(links, epochs)
{:ok, grid} = Batch.grid(epochs, catalog: selected.elements, frame: frame, policy: eop)
{:ok, tile} = Batch.propagate_catalog(selected.elements, 0..(length(selected.ids) - 1), grid)
catalog = Map.merge(tile, %{ids: selected.ids, selection: selected.selection,
                            epochs: epochs, frame: frame, radius_km: 2.0})
```

The first and last knots define the horizon. It must start by the earliest burn, include every burn as an exact knot and cover the encounter window within scenario coverage. Supply unique string ids and object-major little-endian float64 states (x,y,z,vx,vy,vz in km and km/s), shape {objects, epochs, 6}, one status byte per sample. Nonzero status or unreadable samples produce coverage gaps. No gap counts as clear. Use a sufficiently fine grid and check convergence by reducing the step. Cubic Hermite interpolation uses one-sided velocities at impulses. Within that model a nominal cull uses the coordinate bounds of the Bézier controls, padded by the maximum norm of the candidate displacement controls per interval plus roundoff slack. Refinement checks endpoints and stationary distances. The closest sphere hit per object is retained separately for nominal and post-burn trajectories, with secondary-minus-primary RTN components where defined. A hit is a candidate for [subsequent risk assessment](https://www.nasa.gov/cara/training-materials-and-documentation/). Optional `ellipsoid_km: {r,t,n}` semiaxes must fit the sphere. Membership is evaluated only at Euclidean closest approach. It cannot establish continuous ellipsoid clearance.

### Planning a later phase correction

In a caller that also uses maneuver design, take an accepted nonzero frontier row and a later impact row, then use its phase as a first correction estimate.

```elixir
alias Orbital.Foundation.{Epoch, Vector3, Maneuver.ImpulsiveBurn}
alias Orbital.ManeuverDesign.{Designs, Problem}
dv = Vector3.scale(List.to_tuple(row["direction"]), row["pass"]["dv_m_s"] / 1000)
epoch = Epoch.add(scenario.initial_state.epoch, row["burn_s"])
burn = ImpulsiveBurn.new!(:avoid, epoch, dv, :rtn, isp_s: input.isp_s)
base = Problem.new(%{scenario | maneuvers: [burn]}, input.forces, input.integrator)
{:ok, problem} = Designs.phase_return(base, -impact["phase_rad"], deadline_s,
                                      departure: impact["time_s"])
Orbital.ManeuverDesign.solve(problem)
```

Allow enough scenario time after departure. This near-circular design restores the departure orbit, which can differ from the pre-avoidance orbit. Reassess phase drift, feasibility and conjunctions for the complete schedule.

### Measurements

Run the three scripts below from this package with `ERL_FLAGS='+S 1:1' mix run dev/<script>.exs`. These are single runs on a shared host.

- `avoidance_benchmark` uses an equatorial 500 km J2 and drag case with a crossing secondary, ten integer-revolution lead times, six signed axes and five grid samples. Nominal preparation took 92 ms. A prepared prograde ray ran at 144,881 linear evaluations/s over 100,000 points. The 20 bracketed rays averaged 2.5 numerical propagations and 128 ms each, down from 130 ms with full trial arcs. The 40 domain-exhausted rays averaged one propagation and 51 ms each. With the last impact one day after the encounter, truncating trials and continuing only the passing endpoint reduced mean time per bracketed ray from 483 to 139 ms. Larger independent trades can use up to four ordered workers.
- `avoidance_mc` propagates 8,192 seeded execution draws at 0.05 m/s over one revolution. Predicted versus sampled encounter-plane variances were 1.456×10⁻⁴ versus 1.445×10⁻⁴ km² and 9.008×10⁻⁷ versus 8.904×10⁻⁷ km². Gaussian variance sampling errors σ²√(2/(N−1)) were 2.27×10⁻⁶ and 1.41×10⁻⁸ km², giving residuals of −0.45 and −0.74 standard errors.
- `close_benchmark` uses a 60 s grid over one day, one continuously nearby object and repeated distant circular tracks. Preparation includes packing the synthetic tile. Refinement covers one candidate and 1,440 surviving intervals. The final column measures total VM memory after screening.

| Objects | Preparation ms | Cull ms | Refinement ms | VM MiB |
|---:|---:|---:|---:|---:|
| 100 | 2.5 | 43 | 64 | 73 |
| 1,000 | 18 | 422 | 119 | 129 |
| 10,000 | 199 | 3,401 | 97 | 737 |

Decoding both endpoints on every interval previously cost 5,434 ms for 10,000 objects. Carrying the previous sample reduced this to 3,401 ms, above the 2 s single-core target. With `+S 4:4`, ordered object chunks took 43 ms for 1,000 objects and 380 ms for 10,000. These wall times include process and heap effects. The cull uses up to four workers for at least 500,000 samples. Dense catalogs increase survivor cost.

Relative prograde miss errors against numerical propagation with a ±200 s window follow. At 0.5 m/s and ten revolutions the prediction was 60.529 km versus 60.542 km. At 10 m/s the absolute error grew to 2.32 km. These measurements depend on geometry and force model.

| Δv m/s | 1 revolution | 5 revolutions | 10 revolutions |
|---:|---:|---:|---:|
| 0.5 | 0.023% | 0.022% | 0.021% |
| 2 | 0.091% | 0.088% | 0.079% |
| 5 | 0.228% | 0.211% | 0.160% |
| 10 | 0.454% | 0.389% | 0.191% |

### Independent encounter checks

The [model report](../../docs/model_validation_report.md) compares seven
nonzero probabilities to 65-digit integration at 2e−8 relative tolerance.
The zero-radius and remediated cases have exact outcomes. The thin covariance
sweep has a published-to-integrated spread up to 2.76e−4. That table is
informational and does not grade the model.

For rectilinear motion, the two CARA interval vectors use 5e−8 relative
tolerance on each endpoint. The asymmetric radius terms follow
[Coppola, equations 15–16](https://www.agi.com/getmedia/cb5a8520-1c3b-4ac1-9c2a-522e50375e40/Evaluating-the-Short-Encounter-Assumption-of-the-Probability-of-Collision-Formula.pdf?ext=.pdf).
At γ = 1e−16 the multiplier is √2 erfc⁻¹(γ). The independent comparison
takes max(|τ₀|, |τ₁|, τ₁ − τ₀), which can equal the full interval. The
82 defined windows have a 4e−10 relative tolerance. The two unavailable
outcomes require the correct reason.
