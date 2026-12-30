# Earth state replay

Run `tools/check_rust_consumers` from the repository root. The checker
supplies local paths or a pinned local revision with `--git`. The example
uses Rust 1.91, the trajectory clock and the host orientation library.

[The input](src/grid.txt) has one line per absolute J2000 TDB start in
seconds. The first twelve values after the start are first and last TT,
spacing in seconds and the row-major EME2000 to GCRF bias. Each following
triple is a CIP X, Y, s sample in radians up to the final 65 values.
Five daily rows supply UTC, TAI−UTC and UT1−TAI in seconds, xp and yp in
arcseconds and dX and dY in milliarcseconds. The final five groups contain
the scalar ITRF XYZ position and velocity in km and km/s at the start,
end, preceding binary64 instant, start plus one second and start again.

The two starts match the [surface force cases](../../crates/orbital_astro_surface_forces/tests/stages.csv).
The example holds the initial EME2000 vector fixed to isolate frame and
clock effects. The first five Bulletin A rows in
[observed_2024.txt](../../packages/orbital_astro/test/fixtures/earth_orientation/observed_2024.txt)
are relocated to synthetic dates starting one day before the UTC day
containing the first query. Preserve the values, replace the date and MJD
and parse with subdaily corrections disabled. No ephemeris or EOP download is
required. To regenerate the reference use Astro's `Timeline.prepare` with
this series over offsets −1 to 6001 seconds, unpack the first two binaries
as native doubles, and call `FrameTransform.Tree.scalar` and
`FrameTransform.apply` at each query. Bounds are 2e−8 km and 2e−11 km/s
per component across math builds. The inverse round trip uses 1e−9 km and
1e−12 km/s. The [independent PyERFA comparison](../../packages/orbital_astro/test/orbital/astro/frame_tree_test.exs)
uses a separate dated example with measured offsets.
