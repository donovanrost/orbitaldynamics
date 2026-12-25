# Cartesian sequential orbit determination

Run `./generate.sh` to regenerate `reference.csv` with the pinned Orekit 13.1.7 and Hipparchus 4.0.3 dependencies and Earth-orientation input from the adjacent ITRF baseline. The runtime tests read the committed CSV offline.

Two independent filters start from the same perturbed Cartesian prior in EME2000 on 2024-04-12 at 12:00 UTC. Keplerian truth supplies eight measurements at 30-second intervals. The first filter uses full PV. The second alternates two-way half-range and two-way range rate at a WGS-84 site. The numerical filter uses central gravity, a 10 m and 0.1 m/s diagonal prior, and isotropic integrated drift noise with acceleration PSD of 1e-6 m²/s³. Position is in metres and velocity in metres per second throughout the CSV. Each row contains kind, elapsed seconds, observation dimension and components, six Cartesian estimates and 36 row-major covariance entries. The PV case includes the initial and subsequent RTS-smoothed estimates.

Hipparchus `AbstractKalmanFilter.correct` computes the Joseph covariance update. Tight integration makes propagation differences small in the PV comparison. The station model uses the receive-time derivative of light-time range, while Orekit's RangeRate uses its two-participant range-rate observable. On this fixture the resulting posterior position components agree within 4 cm, velocity within 0.3 mm/s and normalized covariance entries within 1e-7. The largest component difference across all station epochs is 0.00401 posterior standard deviations. The PV filter and smoother agree within 2e-8 m and 3e-12 in normalized covariance.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
