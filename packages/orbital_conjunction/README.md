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
