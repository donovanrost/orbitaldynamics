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

The Foster–Estes integral uses Alfano’s reduction to one dimension. The regular path evaluates 64 Gauss–Chebyshev nodes. Narrow covariances and large discs use segmented integration with tail-stable normal probabilities. The plane normal follows relative velocity. Projecting the miss displacement gives the rectilinear closest approach even for aligned or coincident positions. Zero relative velocity returns an error.

The result gives the signed linear TCA offset in seconds, relative speed, folded miss coordinates and standard deviations along the major and minor axes. It flags non-positive-definite primary, secondary and combined position matrices. It reports both raw projected eigenvalues and any clipping to `(1e-4 * radius_km)²`. A nonpositive major eigenvalue is an error. A singular projected covariance at zero radius is also rejected because its remediation floor is zero. Pass `npd: :reject` to reject a projected covariance that needs clipping.

`coppola_bounds_s` gives the linear encounter time interval relative to rectilinear TCA, using a tail parameter of 1e-16. It is unavailable for a non-positive-definite combined covariance. The caller must assess Gaussianity, curvature and covariance evolution separately. These diagnostics characterize the supplied encounter geometry. [NASA CARA handbook](https://www.nasa.gov/wp-content/uploads/2024/01/oce-51-nasa-spacecraft-conjunction-assessment.pdf)

Run `tools/test --jobs 1 orbital_conjunction` from the repository root. Measured CARA comparisons appear in the [model validation report](../../docs/model_validation_report.md). The [fixture provenance](test/fixtures/cara/README.md) describes reproduction and reference differences.

## Triage received CDMs

`Orbital.Conjunction.Screening` produces a `conjunction_screening_report.v1` from a caller-owned collection of KVN and XML messages. The report covers the supplied messages. Operators can inspect each event's update history, the highest selected probability of collision (Pc), and the classification of its latest update. [NASA CARA risk assessment](https://www.nasa.gov/cara/step-2-close-approach-risk-assessment/)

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

Each update records its data-quality checks and their inputs. Null position covariance and, for the mapped SDS/CARA profiles, three diagonal entries each within ±2% of (10 × 6,378,137 m)² suppress recomputation. CARA describes the default position dispersion as ten Earth radii. This band covers both mean and equatorial radius conventions. The same profiles compare time since last observation at TCA with the OD fit duration. Missing evidence stays visible. Passing these checks covers only the evaluated subset of CARA Appendix P. The report counts the latest quality status of each event. Missing inputs yield `insufficient_evidence`. Failed quality checks, ambiguous grouping, Pc disagreement, malformed or conflicting comment evidence, recomputation errors and an indeterminate tier require review. Differences among available radii, non-unity scale factors and non-positive-definite covariance or its remediation are informational. A known high Pc can coexist with a review flag. For `max_of_both`, a known high input establishes high risk even if its counterpart is missing. Incomplete inputs that could change the tier give `indeterminate`. The latest `tier_floor` records the tier supported by the available Pc, and each update retains `selected_pc_lower_bound` when only part of the selected metric is known. Both projected sigmas and miss coordinates are in km. A signed log₁₀ change is defined only for two positive values.

Supply `earth_orientation:` with physical IERS parameters at the relevant instant or a dataset-backed IERS timeline covering the TCA range for ITRF inputs. The replay lock binds the exact member bytes and names, policy, analysis epoch, reference data and report digest. Byte-identical messages with the same originator/message ID use the lowest member name as representative. A conflicting message key excludes all its members. By default the report includes errors for rejected members. Use `on_member_error: :fail` to receive the member accounting as an error when any rejection or conflict occurs. Duplicate paths and invalid collection envelopes fail the entire run.

### Throughput and report size

The benchmark uses inertial KVN states, one namespaced object pair and eight updates per event. Each stage runs in a fresh OS process that retains only the inputs it needs while timed. Run `ERL_FLAGS='+S 2:2' /usr/bin/time -l mix run dev/screening_benchmark.exs build 10000` from the package to measure the full build. Substitute another stage name to measure that stage. Build RSS includes the VM and input collection. Other stage times are medians of three trials after garbage collection on a shared 16 GiB host with OTP 29. [Benchmark](dev/screening_benchmark.exs)

| Measurement | 1,000 CDMs | 10,000 CDMs |
|---|---:|---:|
| Strict decoder (µs/CDM) | 301.2 | 196.0 |
| Decoder and existing Pc adapter (µs/CDM) | 331.2 | 220.1 |
| Assessment from decoded input (µs/CDM) | 119.7 | 120.5 |
| Grouping and summaries (µs/CDM) | 2.8 | 4.0 |
| Complete build including digest (µs/CDM) | 672.2 | 704.2 |
| Canonical report digest (µs/CDM) | 113.6 | 123.3 |
| Contract validation including digest (µs/CDM) | 68.1 | 65.2 |
| JSON serialization (µs/CDM) | 117.6 | 72.9 |
| Serialized bytes | 6,048,217 | 60,521,847 |
| Report term flat size (bytes) | 16,372,600 | 163,693,600 |
| Peak RSS of build invocation (MiB) | 189 | 716 |

The term size counts words as if all subterms were copied without sharing. Sorting the TCA and creation histories gives grouping an O(n log n) upper bound. At these sizes, grouping cost about 3–4 µs per message. The build reclaimed roughly 47,000 heap words per CDM at both sizes. The digest streams canonical event and member rows into SHA-256.

The largest measured build contains 10,000 CDMs and 1,250 events. Extrapolating its observed RSS growth gives about 6 GiB for 100,000 messages, beyond free plus file-backed memory available during the benchmark. A 2023 AMOS study reported about 600,000 daily CDMs across the catalog. [AMOS study](https://ntrs.nasa.gov/citations/20230012741)
