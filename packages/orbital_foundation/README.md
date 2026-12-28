# orbital_foundation

Namespace `Orbital.Foundation`.

Domain-neutral astrodynamics primitives: vectors, quaternions, epochs, frames, state vectors, trajectories, orbit elements, pointing, spacecraft, surface sites, central-body constants, units and argument guards.

## Main modules

- `Orbital.Foundation.Vector3`, `Quaternion`, `Epoch`, `Frame`
- `Orbital.Foundation.StateVector`, `Trajectory`, `OrbitElements`
- `Orbital.Foundation.Spacecraft`, `SurfaceSite`, `CentralBody`, `Pointing`
- `Orbital.Foundation.Units`, `Arguments`, `RuntimeTelemetry`

## Portable estimate tag

The [Rust library](../../crates/orbital_foundation_estimate_tag/src/lib.rs) defines `TagV1<Gps>` and
`TagV1<Scenario>` for a sample, inclusive expiry, quality and source. Supply
`ScenarioEpoch(Gps(...))` explicitly in signed nanoseconds since noon on
2000-01-01 GPS. Mapping subtracts that origin exactly into unsigned scenario
nanoseconds. Either present time before zero returns `None`. Missing samples
map to zero times and have no age. Invalid samples keep their age but never
cover an instant. Both callers pin tag version 1 at compile time. Callers own
arrival, identity and any conversion from UTC.

## Time scales

An `Epoch` stores the whole seconds since 2000-01-01 noon in its declared scale
and a fraction of 0 through 999,999,999,999,999 femtoseconds. Whole seconds
round down, so one femtosecond before noon has seconds −1 and the maximum fraction.

```elixir
a = Epoch.new!(820_540_800, 123_456_789_012_345, :tai)
b = Epoch.add(a, 0, 1)
{0, 1} = Epoch.diff_exact(b, a)
:lt = Epoch.compare(a, b)
{:ok, ^a} = a |> Epoch.to_map() |> JSON.encode!() |> JSON.decode!() |> Epoch.from_map()
```

The JSON form is `{"scale":"tai","seconds":820540800,"femtoseconds":123456789012345}`.
CCSDS calendar text preserves all significant digits through 15 places, printing
at least six by default. Explicit precision rounds ties to even. Nonzero input
digits past the fifteenth cannot be stored and return an error.

Use `Enum.sort(epochs, Epoch)` for chronological order. Compare and subtract
within one scale. Use TAI for elapsed SI seconds across a UTC leap.
`Epoch.diff/2` converts only the interval to floating point. Use this for
integration and `Epoch.add/2` to materialize outputs from an exact origin.
`Epoch.to_seconds/1` projects to a lossy absolute float for numerical models,
planning windows, schedules and sampled event searches. The numeric constructor
`Epoch.new!/2` and `add/2` round the fractional part to the nearest femtosecond
within 1 fs of the supplied number. Precision already lost in a float cannot be recovered.

`Epoch.convert/3` preserves an instant across UTC, TAI, TT, GPS, Galileo, BeiDou, GLONASS, UT1, TCG, TDB and TCB.
For example, `Epoch.convert!(Epoch.new!(0, :utc), :tt)` gives 64.184 TT seconds since J2000 noon.
Pass `ut1_tai:` for continuous UT1, or `ut1_utc:` for a fixed DUT1 on a representable UTC count.
`TimeScale` exposes each numerical conversion directly.

### Navigation system time

| Epoch scale | Nominal reading | First week starts at local system midnight | Broadcast week bits |
| --- | --- | --- | --- |
| `:gps` | TAI − 19 s | 1980-01-06 | 10 (LNAV), 13 (CNAV) |
| `:galileo` (GST) | TAI − 19 s | 1999-08-22 | 12 |
| `:beidou` (BDT) | TAI − 33 s | 2006-01-01 | 13 |

These continuous scales count SI seconds without UTC steps. Each Sunday starts
a new 604,800-second week. The Galileo OS SIS ICD section on GST places week
zero at 1999-08-21T23:59:47 UTC, when GST led UTC by 13 seconds. This is GPS
week 1024. The SANA registry supplies the CCSDS spelling, but its UTC midnight
description would shift the origin by 13 seconds. The BeiDou B1I ICD sections
on the time system and week number place BDT zero at 2006-01-01T00:00:00 UTC,
14 seconds into GPS week 1356. BDT is steered to UTC(NTSC) modulo whole seconds.

`GnssTime.week/1` returns `{:ok, {full_week, whole_seconds, femtoseconds}}`.
Pass the scale and those integers to `GnssTime.from_week/4` for exact input,
or numeric seconds of week to `from_week/3`. Week functions reject dates
before each origin. Fixed offsets extend to earlier dates. A broadcast week
wraps modulo two raised to the transmitted width. Supply a same-scale reference
within half a cycle. Resolution chooses the nearest week to its full week,
breaking ties toward the past and rejecting negative results.

```elixir
alias Orbital.Foundation.GnssTime
{:ok, reference} = GnssTime.from_week(:galileo, 4095, 604_799)
{:ok, 4096} = GnssTime.resolve_week(:galileo, 0, 12, reference)
```

The GLONASS L1/L2 ICD sections on system time and navigation messages and
the leap correction appendix define GLONASS as UTC(SU) + 3 hours. Nominally,
TAI minus GLONASS is TAI minus UTC less 10,800 seconds. Both views use the
same leap publication, including any pinned replacement. The `:glonass` count
uses 86,400 labels per date. An insertion at 02:59:60 returns
`:unrepresentable_utc_leap_second` on conversion to a count. Use
`Glonass.parse/2`, `Glonass.to_tai/2` and `Glonass.from_tai/2` to preserve it.
A deletion skips 02:59:59. Historical readings extrapolate the UTC model,
including its pre-1972 rates.

`GnssTime.glonass_day/2` returns `{:ok, {n4, nt, hour, minute, second, fs}}`
from a civil label or count. `from_glonass_day/2` returns a civil label.
N4 runs from 1 through 31 with no assumed wrap. NT starts at 1 on January 1
of 1996 + 4 × (N4 − 1). The ICD leaves 2100 unspecified. Gregorian counting
gives interval 27 only 1,460 days. For NT alone, `resolve_glonass_day/3`
uses the nearest local date to a GLONASS reference, earlier on ties, and
rejects an invalid nearest interval. These functions take an optional leap handle.

Broadcast clock terms including GGTO, UTC A0/A1, τc and τGPS and differences
between UTC realizations belong to measurement products. The library neither
fetches nor applies them. RINEX time tags GAL and BDT denote GST and BDT.
RINEX GLO uses UTC(SU) hours, so its nominal mapping is `:utc`. CCSDS GLONASS
uses the three-hour shift.

### Civil UTC

`Orbital.Foundation.Utc` stores an integer modified Julian day, second of day and femtoseconds.
Use it for civil labels, including calendar and ordinal ASCII codes with optional trailing Z.
`CalendarTime` also reads and writes calendar and ordinal epochs on uniform scales.

```elixir
alias Orbital.Foundation.{Epoch, Utc}
{:ok, a} = Utc.parse("2016-366T23:59:59.5Z")
{:ok, leap} = Utc.add(a, 1)
{:ok, "2016-12-31T23:59:60.500000Z"} = Utc.format(leap)
{:ok, tai} = Utc.to_tai(leap)
tt = Epoch.convert!(tai, :tt)
{:ok, ^leap} = Utc.from_tai(Epoch.convert!(tt, :tai))
{:ok, b} = Utc.parse("2017-01-01T00:00:00.5Z")
{:ok, {2, 0}} = Utc.diff(b, a)
```

`Utc.format/2` takes `style: :ordinal` and `precision: 0..15`. Rounding ties to even carries to
the next valid label. A modern insertion maps 23:59:60.x to x SI seconds after 23:59:59 ends.
An unannounced :60 returns `:invalid_leap_second`. A deletion skips 23:59:59 entirely and
that label returns `:nonexistent_utc`. `Epoch :utc` always counts 86,400 seconds per date.
Its coordinate differences exclude inserted seconds. `Utc.to_epoch/2` returns
`:unrepresentable_utc_leap_second` during an insertion. Use TAI for elapsed time.

[The offline tables](priv/README.md) start on 1960-01-01. Earlier civil labels and conversions to TAI return
`:utc_before_table`. Plain UTC count labels still parse, sort and format for historical
element sets. They have no assigned TAI instant. Before 1972 the outgoing rate r applies to the entire final minute,
so a signed step Δ in TAI changes its civil length by Δ/(1+r). A label is valid up to,
but excluding, the first tick whose rounded TAI image reaches the next midnight.
For example, 1961-07-31 23:59:59.950000000 is still valid. Civil labels round-trip exactly.
Some historical TAI ticks fall between civil ticks and round-trip within one femtosecond.

`LeapSeconds.provenance/0` identifies both historical and modern publications. Pass a
`LeapSeconds.pin/3` handle to select another modern publication, including as
`leap_seconds: handle` when formatting or converting epochs. After expiry the last known
offset is extrapolated. Use `LeapSeconds.beyond_table?/1` to flag a forecast.

### Barycentric time

TT–TDB defaults to the geocentric approximation in [USNO Circular 179, equation 2.6](https://aa.usno.navy.mil/downloads/Circular_179.pdf#page=29).

At daily TT midnights over both 1972–2100 and 1900–2100 the largest
difference from PyERFA was 9.284 µs, rounded up. Use the full 787-term
Fairhead–Bretagnon series for finer timing, including routes through TCG or TCB.

```elixir
alias Orbital.Foundation.{Epoch, SurfaceSite, TimeScale}
tt = Epoch.new!(800_000_000, 123_456_789_012_345, :tt)
tdb = Epoch.convert!(tt, :tdb, tdb_model: :fairhead_bretagnon)
observer = TimeScale.tdb_observer(SurfaceSite.new!(:station, 45, -73))
model = {:fairhead_bretagnon, observer, 0.25}
offset_s = TimeScale.tdb_minus_tt(Epoch.to_seconds(tt), model)
local_tdb = Epoch.convert!(tt, :tdb, tdb_model: model)
```

The example UT1 fraction is illustrative. Supply the fraction of the UT1 day
since midnight for each event, unchanged for the inverse. Observer coordinates
are east longitude in radians, spin-axis distance in km and signed distance
north of the equatorial plane in km. A UT1 scale conversion separately needs
its usual UT1 offset. Use the split epoch or the small offset directly.
Subtracting two large floating-point epoch readings can lose nanoseconds.

The [ERFA dtdb implementation](https://github.com/liberfa/erfa/blob/v2.0.1/src/dtdb.c)
includes a planetary mass adjustment and a Moyer/Murray observer term.
The latter approximates the Earth velocity dot observer displacement divided
by the speed of light squared. Errors grow with displacement, so terrestrial
accuracy does not extend to spacecraft. On 73,414 daily samples over 1900–2100
at the geocentre and three sites with varying UT1, the largest difference
from PyERFA 2.0.1.5 was below 0.2 fs. This measures implementation agreement.
ERFA reports better than ±3 ns against a DE405-based time ephemeris over
1950–2050. Physical accuracy outside that interval is unquantified here.
Numerically integrated time ephemerides remain the reference. See the
[coefficient source and licence](priv/erfa/README.md).

## Workspace dependencies

`orbital_artifact`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

None registered or consumed.

## Tests

```sh
tools/gate orbital_foundation
cd packages/orbital_foundation && mix test
```

`LeapSecondTable.parse(bytes, :leap_second_dat | :leap_seconds_list)` validates the
IERS calendar or NTP publication and returns an immutable table with an expiry date.
`LeapSecondTable.tai_minus_utc(table, seconds_since_j2000)` queries its transitions.
`LeapSeconds.reconcile(table)` compares the entries and expiry with the compiled baseline,
distinguishing identical tables, extended or older validity, and the first differing entry.
Without an override, `Epoch` uses the compiled baseline. To select a publication,
verify its exact bytes against an independently supplied lowercase SHA-256 once.

```elixir
{:ok, table} = LeapSeconds.pin(bytes, :leap_second_dat, expected_sha256)
{:ok, tai} = Epoch.convert(utc, :tai, leap_seconds: table)
{:ok, ut1} = Epoch.convert(tai, :ut1, leap_seconds: table, ut1_utc: dut1)
```

The same handle works with `TimeScale.utc_to_tai/2` and `TimeScale.tai_to_utc/2`.
Conversion rejects negative steps and conflicting history. A shorter history must
expire by its first omitted transition. From midnight UTC on the expiry date,
the final offset is extrapolated. Check `table.expiry` in UTC seconds since J2000
or enforce the study expiry policy. Calendar UTC cannot represent 23:59:60.

## Geodetic conversion

`Ellipsoid` takes geodetic angles in degrees and lengths in km. The inverse
solves for the reduced latitude β via u = p tan β, where p is the distance
to the rotation axis. With k = 1 − f, the normal equation is
u = k z + a e² u / √(p² + u²). For f ≤ 0.00336 and radius ≥ 0.90 a,
two Newton steps from k z reached 2.3e−16 rad latitude error or less on
the reference grid. Elsewhere, iteration starts at an upper bound on
the magnitude and converges to the largest root. On the equatorial medial
disc the nearest feet tie and the northern one wins. The centre raises.

Run `mix run dev/geodetic_benchmark.exs` for Earth and mixed-grid quartiles.
The [reference grid](../orbital_fixtures/standard_suites/geodetic/grid.py)
samples seven shapes. Its accuracy limits apply only to the sampled inputs.
