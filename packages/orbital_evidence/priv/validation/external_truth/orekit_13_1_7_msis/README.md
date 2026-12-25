# Orekit NRLMSISE-00 comparisons

Run `generate.sh` to regenerate the explicit-input density grid. Both generators pin the Maven container by digest and verify the Orekit 13.1.7 and Hipparchus jars against the adjacent J2 drag envelope's dependency lock.

Run `generate_arcs.sh /path/to/SW-All.csv` under the repository toolchain to regenerate the two three-day J2 arcs. The input used here was [CelesTrak's SW-All.csv](https://celestrak.org/SpaceData/SW-All.csv), SHA-256 `3013379212f4638a48bf72a2bdf49dc9399c146425314a127bd6b77e956448e3`. The converter takes ten daily rows per arc, starting five days before the initial epoch. It transcribes raw fields into Orekit's 130-character input format. Java checks the parsed dates, observed flux, centered flux, daily Ap and eight three-hour Ap values against the original CSV fields before propagation.

Orekit's own CssiSpaceWeatherData computes the previous-day flux, centered flux and seven Ap inputs. Every stage in a three-hour segment queries that provider at the segment midpoint, including the final stage on its right boundary. The next segment uses its own midpoint. Both propagators share a sampled inertial Sun input to isolate atmosphere and drag differences. The Orekit adapter rotates positions into ITRF before both scalar and field density evaluations. DragForce uses automatic differentiation. The orbit starts at the equator in EME2000 and uses nominal IERS 2010 orientation, a 20 s step cap, 250 kg mass, 1 m² area and Cd of 2.2.

The dated output files contain drag and vacuum states at elapsed days 1, 2 and 3. Each row ends with a row-major Cartesian 6×6 state transition matrix. Positions are km and velocities are km/s. From orbital_evidence, run `mix run priv/validation/external_truth/orekit_13_1_7_msis/compare_arcs.exs /path/to/SW-All.csv`. The command checks both three-day positions against a 1 cm tolerance and the storm arc's one-day drag-induced position rows against a relative Frobenius norm tolerance of 0.0001.

The synthetic weather input deliberately varies adjacent days and three-hour slots and supplies monthly Ap to exercise interpolation. The 63 lookup rows compare the observed-to-daily and daily-to-monthly transitions, both lagged daily means, and instants on either side of midnight and three-hour boundaries. All synthetic dates fall after the generator's final supplied leap-second transition.

Each dated partials file stores the initial inertial air velocity in km/s, followed by the three rows of the Orekit Cartesian acceleration Jacobian in position-then-velocity column order. Run `crossing_stm.exs /path/to/SW-All.csv tight` through `mix run` to compare a 250 × 450 km orbit against two Richardson refinements with a 5 s step cap.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
