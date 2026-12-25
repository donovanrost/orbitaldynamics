# Orekit batch orbit determination reference

Run `./generate.sh` to reproduce both CSV files in the pinned Java container. The generator checks the Orekit and Hipparchus hashes in the sibling J2/drag envelope lockfile. It uses the first envelope case, Cartesian EME2000, a spherical exponential atmosphere and constant-rate rotation. DOP853 uses a maximum step of 10 s and a position tolerance of one micrometre.

The observations file contains elapsed seconds and six noisy PV components in km and km/s at 25 epochs. The fixed-seed independent component noise has standard deviations of 3 m and 0.015 m/s. Orekit fits the Cartesian initial state and drag coefficient, starting with a 1 km position error, a 1 m/s velocity error and Cd of 2.0. The fit file contains the seven estimated values, seven physical covariance rows in the same units, then the dimensionless post-fit RMS. Orekit weights each component by its supplied sigma. Correlated fixes have a separate analytic and Monte Carlo verification in the estimation package.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
