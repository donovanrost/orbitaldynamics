# Orekit ground observations

Run `./generate.sh` to regenerate `reference.csv`. The generator reads the observed finals2000A records and checksum-locked Orekit 13.1.7 and Hipparchus dependencies from the [ITRF mission baseline](../orekit_13_1_7_itrf_eop_mission_baseline/README.md). Both implementations use 2024-04-12 12:00 UTC, IERS 2010 simple EOP, WGS-84 sites and EME2000 PV. Fixture rows use SI, including metres for station height. Each row holds station geometry, the spacecraft PV at the receive tag, one reference component, and six Cartesian derivatives where the measurement supplies them. The startPV row carries the independently shifted PV two seconds earlier.

The three sight lines have geometric elevations of 12°, 37° and 63°, and slant ranges of 1,200, 850 and 37,000 km. Range and angular rows use Orekit measurement values and derivatives. Rate references differentiate independently shifted Orekit ranges with a centred fourth-order stencil (0.5 s spacing). Integrated references use two seconds of endpoint differencing. Orekit RangeRate projects the relative velocity onto the line of sight. Our receive-time derivative also accounts for the dependence of emission time on reception time.

| Comparison over both paths | Largest absolute difference |
| --- | --- |
| Range | 0.210 mm |
| Instantaneous rate vs differentiated Orekit range | 0.026 mm/s |
| Integrated rate vs Orekit endpoint differences | 0.0014 mm/s |
| Our rate minus Orekit RangeRate | −0.157 to −0.0031 m/s (signed) |

Two-way values use half the round trip. The atmosphere rows use independently determined event positions, with Niell mapping evaluated per leg for 2.3 m dry and 0.12 m wet zenith delay. The Orekit constant-delay range modifier supplied with the tag-elevation slant delay differs from per-leg mapping by 0.006–0.389 mm in these cases. Further rows check both mapping functions at three dates and record Orekit apparent elevation. The refraction test independently evaluates ITU-R P.834-9 equations (13) and (14) using the Orekit geometric elevation. The ordinary station reference test reads all numerical inputs offline.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
