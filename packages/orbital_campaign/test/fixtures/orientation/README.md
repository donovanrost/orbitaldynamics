# Ground access reference

`finals2000A.all` contains the original fixed-width MJD 51539–51549 records
from [USNO](https://maia.usno.navy.mil/ser7/finals2000A.all), retrieved
2026-12-22. The parent SHA-256 was
`d5d82c50f00c07768116e124da0863c663d2eaaad82661a6950be1f19396d92c`.
Check the eleven records against `dataset.json`. The policy fixture uses
`Finals2000A.excerpt/3` for a day starting at J2000 TDB, retaining MJD
51543–51547 including padding. The 940-byte excerpt has SHA-256
`14c340866d3382cc52edd5c4d5b5e92a9e0fc71a807bbefb1337282955ed7556`.
The 2026 cases use orbital_astro's bundled `finals2000A.daily`.

## Reproduction

From the orbital_campaign package run

```sh
MIX_ENV=test mix run dev/access_reference.exs /tmp/anchors.json
uv run --no-project --with pyerfa==2.0.1.5 python dev/access_reference.py /tmp/anchors.json
```

The export supplies ten-second J2/drag state anchors at an initial position
of (7000, 0, 0) km. The reference independently evaluates cubic Hermite
positions and interpolates Bulletin B on four daily nodes (uniform TAI
spacing, no leap in either interval). It uses ERFA geocentric time conversion,
frame bias, X/Y/s with observed dX/dY, [ERA](https://github.com/liberfa/erfa/blob/master/src/era00.c)
and [polar motion and CIO composition](https://github.com/liberfa/erfa/blob/master/src/c2tcio.c)
following IERS Conventions 2010 chapter 5. ERFA `gd2gc` supplies the WGS-84
site. A one-second scan and 35 bisections per crossing locate 5° elevation.
`access.json` records seconds since each start. Tests require the same single
window and both endpoints within 100 µs for each case.

The production bracket contributes up to 0.5 µs at its midpoint. Reference
rounding contributes 0.005 µs. A 10 µs TDB–TT discrepancy moves an equatorial
site by under 5 mm at 0.47 km/s, small against kilometre-per-second crossing
speeds here. CIP table interpolation at a few femtoradians contributes below
a micrometre at these radii. The tolerance leaves margin for floating-point
epoch arithmetic. This checks access on common anchors and EOP data. It
does not bound orbit errors or grazing contacts. The separate
[Orekit frame comparison](../../../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_itrf_eop_mission_baseline/README.md)
checks the frame leg to about 0.49 mm.

## Timing comparison

At J2000 the old zero-phase rotation put the 0° equatorial station in view
from 0 to 344.062706 s. With the same inputs, Earth rotation angle (ERA)
starts near 280.19394° and no pass occurs in 600 s. Moving the station to
79.81° E gives a clipped pass ending at 344.130444 s. The 0.067738 s
difference includes the rounded longitude change and the 0.7 m increase
in equatorial site radius. The dynamics radius stays 6378.1363 km.

To isolate orientation, compare the physical chain with a constant spin
initialized at the same ERA, using identical WGS-84 sites and trajectories.
Positive values mean a later crossing with physical orientation.

| Epoch | Station and orbit | Acquisition Δs | Loss Δs |
| --- | --- | ---: | ---: |
| J2000 | 0°, equatorial, clipped | 0 | +0.000079 |
| J2000 | 0°, equatorial | +0.000084 | +0.000076 |
| J2000 | 45° N, inclined | +0.021420 | +0.018544 |
| 2026-10-17 | 0°, equatorial | +0.008150 | −0.004201 |
| 2026-10-17 | 45° N, inclined | −2.127598 | −1.934183 |

The differences include pole tilt (about 500 arcseconds in 2026), the CIO
locator, polar motion and the nominal spin-rate difference of about
1.47 × 10⁻¹² rad/s. The CIO chain has no equation-of-equinoxes term.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
