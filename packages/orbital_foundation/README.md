# orbital_foundation

Namespace `Orbital.Foundation`.

Domain-neutral astrodynamics primitives: vectors, quaternions, epochs, frames, state vectors, trajectories, orbit elements, pointing, spacecraft, surface sites, central-body constants, units and argument guards.

## Main modules

- `Orbital.Foundation.Vector3`, `Quaternion`, `Epoch`, `Frame`
- `Orbital.Foundation.StateVector`, `Trajectory`, `OrbitElements`
- `Orbital.Foundation.Spacecraft`, `SurfaceSite`, `CentralBody`, `Pointing`
- `Orbital.Foundation.Units`, `Arguments`, `RuntimeTelemetry`

## Time scales

`Epoch.convert/3` preserves an instant across UTC, TAI, TT, GPS, UT1, TCG, TDB and TCB.
For example, `Epoch.convert!(Epoch.new!(0, :utc), :tt)` gives 64.184 TT seconds since J2000 noon.
Pass the signed `ut1_utc:` offset at the instant when converting UT1.
`TimeScale` exposes each numerical conversion directly. GPS week helpers take full weeks since
1980-01-06, while the fixed GPS–TAI scalar relation also extends to earlier dates.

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
`Epoch` conversions always use the compiled baseline.
