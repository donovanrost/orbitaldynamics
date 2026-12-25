# orbital_foundation

Namespace `Orbital.Foundation`.

Domain-neutral astrodynamics primitives: vectors, quaternions, epochs, frames, state vectors, trajectories, orbit elements, pointing, spacecraft, surface sites, central-body constants, units and argument guards.

## Main modules

- `Orbital.Foundation.Vector3`, `Quaternion`, `Epoch`, `Frame`
- `Orbital.Foundation.StateVector`, `Trajectory`, `OrbitElements`
- `Orbital.Foundation.Spacecraft`, `SurfaceSite`, `CentralBody`, `Pointing`
- `Orbital.Foundation.Units`, `Arguments`, `RuntimeTelemetry`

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

`Epoch.convert/3` preserves an instant across UTC, TAI, TT, GPS, UT1, TCG, TDB and TCB.
For example, `Epoch.convert!(Epoch.new!(0, :utc), :tt)` gives 64.184 TT seconds since J2000 noon.
Pass `ut1_tai:` for continuous UT1, or `ut1_utc:` for a fixed DUT1 on a representable UTC count.
`TimeScale` exposes each numerical conversion directly. GPS week helpers take full weeks since
1980-01-06. `Epoch.gps_week/1` returns `{:ok, {week, whole_seconds, femtoseconds}}` for a GPS epoch. Pass the three integers to `Epoch.from_gps_week/3` for an exact round trip. The fixed GPS–TAI scalar relation also extends to earlier dates.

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

TT–TDB uses the geocentric approximation in [USNO Circular 179, equation 2.6](https://aa.usno.navy.mil/downloads/Circular_179.pdf#page=29).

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
