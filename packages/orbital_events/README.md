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
cd packages/orbital_events && mix test.fast
```
