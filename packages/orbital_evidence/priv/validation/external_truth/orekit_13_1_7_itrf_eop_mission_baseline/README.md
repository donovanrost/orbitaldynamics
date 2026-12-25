# Orekit physical mission baseline

This two-hour matched J2 trajectory starts on 2024-04-12 at 12:00 UTC. The orbital
elements, gravity parameters and station coordinates come from the reference illumination
mission. The fixture selects the physical epoch, integration step and output grid.
The Java generator integrates Newtonian gravity and EME2000-axis J2 with DP853 and emits
25 Cartesian position and velocity samples in EME2000 and ITRF, plus WGS-84 topocentric
range and geometric elevation. Positions and ranges use metres, velocities use m/s and
elevations use degrees.

Both implementations use the same eleven daily records from the astro package's observed
2024 finals2000A snapshot (lines 98–108), final Bulletin B pole coordinates and UT1,
and TAI minus UTC of 37 s. The short UTC offset table is applicable only to this arc.
Orekit uses IERS 2010 simple EOP (subdaily tides disabled). The Elixir CIO velocity
transform includes the LOD-adjusted TIRS spin. It omits the time derivatives of the
precession-nutation and polar-motion matrices. At this radius, CIP motion of a few
picoradians per second contributes tens of µm/s, consistent with the observed
velocity floor. Polar-motion rates are smaller. The April 12 Bulletin A and B UT1
values differ by 28.6 µs (about 15 mm at this radius), well above the 0.49 mm
frame-only position residual obtained using Bulletin B.

| Comparison | Peak position or range | Peak velocity or elevation | Acceptance bounds |
| --- | ---: | ---: | --- |
| J2, 10 s RK4 vs DP853 | 15.62 mm | 18.54 µm/s | 50 mm, 50 µm/s |
| Frame only, same Orekit states | 0.49 mm | 40.77 µm/s | 2 mm, 100 µm/s |
| Propagation and frame | 15.64 mm | 42.96 µm/s | 52 mm, 150 µm/s |
| Station range and elevation | 7.52 mm | 6.05e-8 deg | 52 mm, 1e-5 deg |

With a 5 s RK4 step the inertial maxima fall to 0.94 mm and 1.12 µm/s, consistent
with fourth-order convergence. The frame budget covers measured interpolation and
velocity-model differences. End-to-end thresholds sum the propagation and frame budgets.
Range is Lipschitz in target position and elevation uses a conservative angular bound.
A zero-EOP control gives 15.31 m and 16.78 mm/s for the same frame-only comparison.

Ordinary verification reads the pinned bundle offline. To regenerate the ephemeris, run
`./generate.sh /tmp/mission-reference.json` from this directory and compare with
`reference-output.json`. The script uses the pinned arm64 container and checksum-locked
Maven dependencies. To reproduce the input properties run
`mix run /absolute/path/to/export_inputs.exs /tmp/mission-inputs` from
`packages/orbital_mission_reference`. The manifest binds source sizes and hashes,
the dependency lock, and the reference bytes. Review all identity changes on regeneration.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
