# Crosslink timing oracle

Run `mix run dev/orekit/check.exs` from the package directory. It compares
the packed search to the checked-in edge times (seconds from J2000) and
requires matching counts and agreement within one microsecond.
To regenerate, run `dev/orekit/generate.sh` with Docker. The script verifies
the pinned jars before use. Set `JARS` to an existing jar directory for
offline regeneration with the cached image.

Both calculations use two circular orbits at 7000 km with gravitational
parameter 398600.4418 km³/s², zero nodes, inclinations 0 and 1.2 radians,
and initial arguments of latitude 0 and 0.2 radians. The run covers one
day with 10 s checks. The ellipsoid uses WGS84 radii with the pole fixed
along GCRF +Z. The synthetic Sun stays at (150000000, 0, 0) km.

Orekit 13.1.7 propagates both orbits with KeplerianPropagator.
InterSatDirectViewDetector uses an 80 km skimming altitude.
AngularSeparationDetector uses the Sun as beacon, A as observer and B as
target with a 1.55 rad threshold. Both searches use a 1 ns root tolerance.
The packed side generates states independently by trigonometry and refines
with cubic Hermite interpolation. The initial geometry and physical
assumptions are shared. The timing checks exercise independent clearance,
angular separation and root calculations. They do not validate a solar
ephemeris, Earth orientation or a force model.
