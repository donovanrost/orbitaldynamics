# Cartesian and orbit-relative covariance reference

Run `generate.sh` to reproduce the two CSV files. The generator uses the pinned
J2+drag scenarios, integrator, container and dependency hashes from the adjacent STM
and envelope references. The separate ITRF transform uses the mission baseline's
observed finals2000A data at its April 2024 epoch.

Each reference row gives case, elapsed seconds, acceleration (km/s²), then lower triangles
in row order. The blocks are Cartesian 6D from StateCovarianceMatrixProvider, joint
Cartesian plus Cd from the harvested derivatives, then rotating QSW, inertial QSW, VNC
and TNW. The covariance entries use km, km/s and dimensionless Cd. Each ITRF row gives
elapsed seconds followed by the Cartesian 6D Earth-fixed lower triangle.

The ITRF tolerance includes the measured frame and Earth-orientation agreement with Orekit. The inertial and local-frame comparisons isolate the covariance algebra more tightly.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
