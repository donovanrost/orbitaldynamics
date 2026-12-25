# Cartesian unscented orbit determination

Run `./generate.sh` to regenerate `reference.csv`. It verifies the pinned Orekit 13.1.7 and Hipparchus 4.0.3 jars against the adjacent ITRF baseline’s lockfile. Library tests read the committed CSV offline.

The generator uses the prior, EME2000 trajectory, WGS-84 station and eight 30-second updates from the [sequential reference](../orekit_13_1_7_sequential/README.md). Each filter uses Orekit’s `UnscentedKalmanEstimator`, a six-dimensional Cartesian state and constant discrete process noise. The PV transform uses α = 1, β = 2 and κ = 0. The alternating two-way range and range-rate transform uses the Hipparchus defaults, including α = 0.5. Rows contain the case, elapsed seconds, measurement dimension and values, state, and row-major covariance. Position is in metres and velocity in metres per second.

Across all eight updates, the largest difference in estimated components divided by their Orekit posterior standard deviations was 3.5e-9 for PV and 0.00401 for station measurements. The largest covariance differences divided by σᵢσⱼ were 2.0e-9 and 9.5e-8 respectively. The station models differ in their receive-time range-rate treatment.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
