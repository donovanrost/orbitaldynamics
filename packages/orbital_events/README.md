# orbital_events

Namespace `Orbital.Events`.

Event search and detection over trajectories: the event-detector contract, bounded scalar event search, detector-wide timing tolerance and the sampled-detector model-validation records.

## Main modules

- `Orbital.Events.EventSearch`
- `Orbital.Events.EventDetector` behaviour
- `Orbital.Events.EventTiming`
- `mix orbital.events.demo`

## Workspace dependencies

`orbital_assurance`, `orbital_astro`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:model_validation_providers`: `Orbital.Events.ValidationRecords`.

## Tests

```sh
tools/gate orbital_events
cd packages/orbital_events && mix test
```

### Eclipse windows

`Eclipses.detect/2` uses finite solar and occulter discs. Its default is Earth
and the analytic Sun. Pass prepared geocentric Sun and Moon position handles as
`sun: sun, moon: moon` for lunar shadow. Each result covers a union of outer
contacts and contains per-body intervals for any obscuration, umbra and antumbra.
`any_obscuration_duration_s` and `umbra_duration_s` measure unions across both
bodies. Antumbra contributes only to any obscuration. Event metadata records active
occulters and limits. Interior minimum searches can bracket nested contacts within a sample pair and grazing
outer contacts adjacent to a sampled minimum. Very long sample gaps can still hide multiple extrema.
Windows that extend outside the sampled span are clipped.

In the six-hour LEO benchmark, the first complete Earth eclipse began 3.937 s
earlier and ended 4.148 s later than the direction-only cylinder, extending any
obscuration by 8.085 s on the same trajectory and analytic Sun. On one Apple M1
scheduler, searching the six-hour arc at 10 s cadence took approximately 6 ms
(cylinder), 8 ms (conical Earth), and 13 ms (Earth and Moon). The corresponding
30-day GEO searches at 300 s cadence took 26, 42 and 69 ms. At 60 s cadence the 21.83 s August lunar totality was recovered
with both edges within 10 µs of Orekit. The verified daily campaign Sun table uses
linear Cartesian interpolation. Its three covered daily midpoints differed from
DE440s by 5688–5692 km, dominated by radial chord sag. At one-minute intervals
over the three days, the maximum direction difference was 0.0426 arcsec and the
maximum relative distance error was 3.87 × 10⁻⁵ (approximately the same relative
error in apparent solar radius). A prepared SPK Sun can be supplied for finer geometry.
