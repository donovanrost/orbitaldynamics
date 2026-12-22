# Orbital Conjunction

Compute the probability that two independently distributed Gaussian positions cross a circular combined hard-body region during one short, rectilinear encounter. Supply both states and their covariances at the same physical epoch near closest approach.

```elixir
alias Orbital.Conjunction
{:ok, result} = Conjunction.assess(primary, {:rtn, primary_km2},
                                  secondary, {:inertial, secondary_km2}, 0.010)
result.probability
```

Both states are Earth-centered `Orbital.Foundation.StateVector` values in a common inertial frame. Positions and velocities use km and km/s. Covariances are symmetric matrices in km², as lists or tuples of rows. Only the leading 3×3 position block enters the calculation. RTN axes belong to the individual object. A catalog caller supplies the resolved position covariance and its declared frame.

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

The [example policy](test/fixtures/example_screening_policy.json) declares inclusive high and elevated Pc thresholds, the metric to compare, a log₁₀ discrepancy tolerance, a TCA grouping tolerance in seconds, an ordered radius-source list and a mapping from exact originator names to convention profiles. Optional fields set minimum accepted residuals (%), maximum weighted RMS by object type, and escalation to high when the reported miss (m) is within the resolved radius (m). The example's 10⁻⁴ and 10⁻⁷ thresholds are mission choices. The SDS handbook prints powers as “e^-4” and “e^-7” in its reportability table. The example uses decimal powers of ten. [NASA handbook](https://ntrs.nasa.gov/citations/20230002470) · [Spaceflight Safety Handbook, Annexes A and C](https://www.space-track.org/documents/SFS_Handbook_For_Operators_V1.7.pdf)

Each originator has its own event series. An explicit conjunction identifier takes precedence. Otherwise, messages for the same unordered pair of catalog names and object designators are sorted by TCA and clustered within the policy tolerance of the earliest TCA in each cluster. A fallback event ID identifies the cluster in this collection. Adding an earlier TCA can change its anchor and ID on a later run. Select a tolerance that accommodates prediction drift and separates repeated encounters for the orbit regime. Overlapping explicit and inferred identities, close cluster boundaries and explicit identifiers shared across different pairs require review. Updates are ordered by creation instant, then message identifier and member name. Times ending in `_tai_s` use TAI seconds since J2000. Each update retains both objects in wire order. The `reported` map uses CCSDS field names and units (relative position in m, relative speed in m/s). Draft percentile Pc values remain paired with their percentiles. [CCSDS draft CDM](https://ccsds.org/wp-content/uploads/gravity_forms/9-6f599803174a64f5da08b9814720b5c4/2025/02/508x0p11.pdf)

The radius sources are `caller_combined` (supply `caller_combined_m`), `cara_relative_hbr`, `ccsds_hbr_pair`, `operator_hbr_pair`, and `exclusion_radius_pair`. Each pair requires two values from the same source. The first complete policy choice wins. Other available candidates remain visible. SDS operator radius zero means unspecified. A CARA combined HBR comment immediately before OBJECT1 is stored by the KVN reader in that object's metadata comments. The report records the decoded block, matched text and value. Recognized scale factors and density-consider-parameter (DCP) values are recorded as delivered. The independent Pc uses the delivered covariance. Radius differences, method, frame transformation and remediation can all contribute to a reported/recomputed Pc discrepancy. [SDS field example](https://www.space-track.org/documents/New_CDM_format_HTML_example_NearEarth.html) · [CARA fixture provenance](test/fixtures/cara/README.md)

Each update records its data-quality checks and their inputs. By default, null position covariance and, for the mapped SDS/CARA profiles, three diagonal entries each within ±2% of (10 × 6,378,137 m)² suppress recomputation. CARA describes the default position dispersion as ten Earth radii. This band covers both mean and equatorial radius conventions. The same profiles compare time since last observation at TCA with the OD fit duration. Missing evidence stays visible. Passing these checks covers only the evaluated subset of CARA Appendix P. The report counts the latest quality status of each event. Missing inputs yield `insufficient_evidence`. Failed quality checks, ambiguous grouping, Pc disagreement, malformed or conflicting comment evidence, recomputation errors and an indeterminate tier require review. Differences among available radii, non-unity scale factors and non-positive-definite covariance or its remediation are informational. A known high Pc can coexist with a review flag. For `max_of_both`, a known high input establishes high risk even if its counterpart is missing. Incomplete inputs that could change the tier give `indeterminate`. The latest `tier_floor` records the tier supported by the available Pc, and each update retains `selected_pc_lower_bound` when only part of the selected metric is known. Both projected sigmas and miss coordinates are in km. A signed log₁₀ change is defined only for two positive values.

Supply `earth_orientation:` with physical IERS parameters at the relevant instant or a dataset-backed IERS timeline covering the TCA range for ITRF inputs. The replay lock binds the exact member bytes and names, policy, analysis epoch, reference data and report digest. Byte-identical messages with the same originator/message ID use the lowest member name as representative. A conflicting message key excludes all its members. By default the report includes errors for rejected members. Use `on_member_error: :fail` to receive the member accounting as an error when any rejection or conflict occurs. Duplicate paths and invalid collection envelopes fail the entire run.

### Covariance realism

Each object records `covariance.source` as `supplied`, `unavailable` or `assumed`. To use an assumption, evaluate the catalog policy at the CDM's TCA and pass the resulting `{:assumed, evidence}` to screening. Index 0 selects OBJECT1 and index 1 selects OBJECT2. For example, `assumed_covariance: %{{"pass-01.cdm", 1} => evaluated}` supplies the secondary's RTN position covariance in km². The member must be the accepted representative, and the wire covariance must be absent or a recognized default. Replay binds the complete injected evidence, including the query epoch and model digest.

The bundled GP rule uses daily RTN RMS against precise orbits for two low-altitude satellites during low solar activity. Population averages include along-track bias and give limited information about individual objects and distribution tails. Each assumed update retains its original quality checks, nominal Pc and common-scale maximum as a sensitivity measure. Hall variation requires velocity covariance and reports a skip for these position-only inputs. [Catalog rules and calibration coverage](../orbital_orbit_data/README.md#calibrated-gp-covariance)

With one supplied covariance, the density of the sum of independent Gaussian errors is bounded by the supplied Gaussian's peak density in the encounter plane. Multiplying by the disc area gives an upper bound `min(1, r²/(2 σ₁ σ₂))` independent of the assumed object's error scale. The report carries the bound when the supplied projection is sufficiently conditioned and requires no remediation. A bound strictly below the elevated threshold clears the assumption-specific review reason. The event still reflects every independent quality or review finding. Two assumed objects give `no_supplied_covariance`.

The optional policy block `diagnostics` sets `max_probability` to `always` (default) or `decision_relevant`, and `variation_pc_floor` to a probability (default zero). The example chooses a floor of 10⁻⁹. Common-scale maximization can be skipped when an upper bound over all scales lies below the elevated threshold. Assumed updates always evaluate the maximum. Variation can be skipped when the recomputed nominal Pc is below the configured floor. This choice can suppress a variation-based review finding. Skips retain their reason and decision threshold or bound, and the report counts them separately.

### Throughput and report size

Each timed build decodes, groups and hashes the full input. Run `ERL_FLAGS='+S 2:2' /usr/bin/time -l mix run dev/screening_benchmark.exs build 10000 mixed` from this package. Omit `mixed` for the single geometry. Append `always` to force both diagnostics on. The mixed run cycles the workbook and displaces every other secondary by 1,000 km along the input X axis. Each result below is the median of three fresh processes on a shared host. The previous implementation was commit `652a4362c`. All builds used the same benchmark script and inputs, alternating execution order between revisions. The single workload repeats the first workbook geometry, while half the mixed workload has a large miss displacement and a different diagnostic sampling cost. RSS includes the VM and inputs. [Benchmark](dev/screening_benchmark.exs)

| Geometry and diagnostics | 1,000 CDMs, µs/CDM | Peak RSS, MiB | 10,000 CDMs, µs/CDM | Peak RSS, MiB |
|---|---:|---:|---:|---:|
| Single, previous implementation | 1,872 | 176 | 3,232 | 894 |
| Single, always | 1,659 | 173 | 1,335 | 622 |
| Single, example policy | 2,413 | 175 | 1,542 | 676 |
| Mixed, previous implementation | 2,618 | 160 | 1,588 | 776 |
| Mixed, always | 1,288 | 160 | 1,474 | 687 |
| Mixed, example policy | 1,236 | 168 | 1,029 | 813 |

The single-geometry policy skipped zero diagnostics. Its 1,000-message timing range overlapped the previous implementation. In the mixed 10,000-message run the policy reduced median build time from 1,588 to 1,029 µs/CDM, while median peak RSS rose from 776 to 813 MiB. The build still retains the input collection and the complete report.

The single-geometry report grew from 6,920,094 to 6,990,425 bytes at 1,000 messages and from 69,240,600 to 69,940,933 bytes at 10,000 with the example policy. In the mixed 1,000-message run the policy skipped 470 maxima and 545 variations. A separate single-update screening build took 669 µs with an assumed secondary and 1,325 µs with two supplied covariances and both diagnostics. Reproduce that comparison with the `assumed 100 always` benchmark stage, then append `supplied`.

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
