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
Pass the signed `ut1_utc:` offset at the instant when converting UT1.
`TimeScale` exposes each numerical conversion directly. GPS week helpers take full weeks since
1980-01-06. `Epoch.gps_week/1` returns `{:ok, {week, whole_seconds, femtoseconds}}` for a GPS epoch. Pass the three integers to `Epoch.from_gps_week/3` for an exact round trip. The fixed GPS–TAI scalar relation also extends to earlier dates.

`LeapSeconds.provenance/0` identifies the bundled IERS table. UTC–TAI conversion starts in 1972
and extrapolates the last known offset after expiry. Use `LeapSeconds.beyond_table?/1` to flag a
forecast. An inserted leap second returns an error when the destination requires calendar UTC.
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
