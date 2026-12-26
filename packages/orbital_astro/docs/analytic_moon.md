# Analytic Moon for Earth-centred studies

Use the analytic Moon when a local kernel is unavailable and the errors below
fit the study. For precision work, prepare the Moon from a caller-supplied
SPK. Omitting the Moon still leaves lunar gravity and occultation off.

```elixir
alias Orbital.Astro.Environment.{AnalyticMoon, AnalyticSun, Ephemeris}
alias Orbital.Foundation.Epoch

window = {Epoch.new!(0, :tdb), Epoch.new!(86400, :tdb)}
{:ok, moon} = AnalyticMoon.prepare(window)
{:ok, sun} = AnalyticSun.prepare(window)
{position_km, velocity_km_s} = Ephemeris.state(moon, 120.0)
samples = Ephemeris.batch(moon, [0, 120, 86400])
```

Use `outputs: :position` for a smaller handle when velocity is unnecessary.
Pass the handle as `moon:` for conical eclipse detection and radiation pressure,
as the first element of a third-body or solid-tide tuple, or to
`SphericalScene.with_moon!(scene, moon)` for a `moon_limb` pointing rule.
Station motion requires both state handles. The direct analytic Sun remains
the default for eclipse studies. For a single lunar position use
`AnalyticMoon.position(tdb_seconds)`.

## Model and coverage

The geometric vector runs from Earth to Moon on EME2000 axes in km.
The closed interval is 1950-01-01 through 2100-01-01 at midnight TDB.
The model takes TDB seconds past J2000 as dynamical time, following
[ERFA moon98](https://github.com/liberfa/erfa/blob/master/src/moon98.c)
note 4. Preparation accepts Epochs and the same `time_options` as SPK
preparation. Out-of-range requests return
`{:error, {:outside_ephemeris_coverage, 301, 399, t}}`. Prepared queries
are restricted to the requested window.

The implementation uses the 60 longitude/range and 60 latitude terms of
Meeus, *Astronomical Algorithms*, second edition, chapter 47, with the Simon
mean longitude and no light-time correction. We follow ERFA moon98 in using
positive T⁴/113065000 for D and positive T³/3526000 for F. These signs
differ from the printed Meeus equations and affect the arguments by less
than 0.01 arcsec over this interval. The IAU 2006 ecliptic of date
rotates to GCRS, then frame bias gives EME2000. See the
[ERFA notice](../priv/lunar/ERFA_LICENSE). There is no aberration correction.

Each two-day record interpolates nine Chebyshev roots. Differentiating the
fitted position includes motion of the ecliptic basis. The Sun uses degree
10 over 1/16 Julian year to align with its basis changes. Records start on a
fixed J2000 grid so overlapping windows agree.

Against the direct Sun, the fitted Sun differed by at most 0.062 m and
0.018 mm/s (rounded up) over the same 150 years. Samples include the
12-hour grid, every record boundary and one second on either side.
Fourth-order finite differences use a two-hour step and switch to a
one-sided stencil near annual knots to stay within a single linear basis
segment. At a knot, the derivative comes from the segment on the right.

The prepared identity hashes
the versioned model, grid, window and outputs. The handle carries the source,
model span, grid and sampled error evidence in `provenance`.

`Moon.enclosure` bounds the selected interpolant and returns `:unknown`
across records. The measured errors below are samples, not guaranteed
limits. For clearance, increase `minimum_angle_deg` by a mission margin
covering both direction and apparent radius. For example, with a chosen
position allowance E and minimum observer distance D, allow asin(E/D)
for direction plus asin(R/(D−E)) − asin(R/D) for radius, in degrees,
where R is the lunar radius and D > R + E.

## DE440 comparison

The full [DE440s kernel](../test/fixtures/ephemeris/README.md) supplied
109,575 epochs at 12-hour intervals including both endpoints. Each cell
shows maximum / RMS. Direction uses atan2 of cross-product norm and dot
product. Direct velocity uses a centred 20 s offset on either side and
a second-order one-sided difference at the two coverage endpoints.

| Source | Direction (arcsec) | Range (km) | Position (km) | Velocity (mm/s) |
|---|---:|---:|---:|---:|
| Direct | 18.3364 / 2.8996 | 12.8873 / 2.9670 | 31.7785 / 6.0990 | 169.560 / 35.580 |
| Prepared | 18.3364 / 2.8996 | 12.8873 / 2.9670 | 31.7785 / 6.0990 | 169.562 / 35.580 |
| Prepared, committed excerpt only | 8.7213 / 2.9846 | 10.0068 / 2.9555 | 17.6162 / 6.2071 | 127.177 / 38.224 |

The prepared model declares rounded-up sampled maxima of 18.34 arcsec,
12.89 km range and 31.78 km position. Against direct evaluation the
largest fit differences were 0.00233 m and 0.0494 mm/s, rounded up.
Prepared maxima by ten-Julian-year interval from the lower endpoint follow.

| Start year | Direction (arcsec) | Range (km) | Position (km) | Velocity (mm/s) |
|---|---:|---:|---:|---:|
| 1950 | 12.679 | 11.504 | 22.137 | 162.106 |
| 1960 | 18.336 | 12.817 | 31.778 | 169.562 |
| 1970 | 13.413 | 12.212 | 23.355 | 159.843 |
| 1980 | 17.428 | 12.396 | 30.244 | 159.437 |
| 1990 | 17.667 | 12.887 | 30.640 | 155.239 |
| 2000 | 13.514 | 11.270 | 23.657 | 143.447 |
| 2010 | 13.103 | 10.606 | 22.742 | 148.037 |
| 2020 | 11.056 | 10.659 | 19.903 | 146.567 |
| 2030 | 14.715 | 10.128 | 25.524 | 146.602 |
| 2040 | 12.773 | 11.593 | 22.435 | 151.158 |
| 2050 | 10.811 | 11.965 | 19.648 | 146.766 |
| 2060 | 12.588 | 10.790 | 22.466 | 151.168 |
| 2070 | 12.452 | 12.485 | 21.651 | 144.345 |
| 2080 | 12.383 | 11.684 | 22.268 | 146.773 |
| 2090 | 12.342 | 12.242 | 21.673 | 136.593 |

## Contacts and gravity

Holding the DE440 Sun fixed, the following shifts are analytic minus DE440
contact times in seconds. Five-second brackets and bisection to 10 µs
locate spherical geometric contacts. The August 12, 2026 examples use
circular observers near the shadow axis. The March 3 lunar eclipse uses
the Moon centre as the observer and Earth as the occulter. These shifts
depend on crossing speed and cannot bound grazing contacts.

| Observer | Penumbra entry | Penumbra exit | Umbra entry | Umbra exit |
|---|---:|---:|---:|---:|
| LEO, 6,878 km radius | −1.213 | −1.250 | −1.186 | −1.195 |
| Equatorial GEO, 42,164 km radius | +2.784 | +2.339 | +2.461 | +2.886 |
| Moon centre | +5.657 | +4.751 | +5.582 | +4.825 |

The differential lunar acceleration uses 1,440 uniformly spaced samples
over one revolution from each August reference epoch. Relative error divides
by the magnitude of the DE440 lunar acceleration at the same spacecraft position.

| Orbit | Absolute max / RMS (km/s²) | Relative max / RMS |
|---|---:|---:|
| LEO | 6.278e−14 / 5.428e−14 | 9.109e−5 / 6.911e−5 |
| GEO | 5.384e−13 / 3.709e−13 | 7.808e−5 / 5.959e−5 |

## Cost

Warm seven-run medians on an M1 Pro with one scheduler, Elixir 1.20.4,
OTP 29.0.5. The 10,000 ordered epochs span a year. Batch reductions
are per process and reclaimed words are VM-wide GC deltas per epoch,
including collection after the call. Serialized bytes use external term size.

| Source | Scalar µs | Batch ms | Batch reductions/epoch | GC words/epoch | Bytes/year |
|---|---:|---:|---:|---:|---:|
| SPK position | 0.570 | 7.745 | 32.5 | 179 | 32,324 |
| Analytic position | 0.426 | 5.984 | 28.6 | 129 | 46,017 |
| SPK state | 1.061 | 15.697 | 56.1 | 346 | 58,817 |
| Analytic state | 0.764 | 12.217 | 48.2 | 246 | 81,150 |

A direct lunar position took 8.52 µs. The two-day grid traded more storage
for faster queries than a four-day degree-10 trial (0.42 vs 0.48 µs per
position, roughly 81 vs 50 kB/year for states). Reuse prepared handles.

| State preparation | 1 day | 30 days | 365 days |
|---|---:|---:|---:|
| Moon | 0.140 ms | 1.435 ms | 15.666 ms |
| Sun | 0.014 ms | 0.068 ms | 0.225 ms |

Reproduce from `packages/orbital_astro` with the local kernel. The
[reference cases](../test/support/moon_reference.ex) specify the orbit
bases, epochs and contact functions. See also the
[force measurements](numerical_propagation.md).

```sh
MIX_ENV=test DE440_KERNEL=/path/to/de440s.bsp mix run dev/moon_accuracy.exs
ERL_FLAGS="+S 1:1" mix run dev/moon_bench.exs
```
