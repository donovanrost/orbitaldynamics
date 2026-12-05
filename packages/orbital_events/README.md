# orbital_events

Namespace `Orbital.Events` (after the rename barrier; modules are still `OrbitalDynamics.*`).

The event search engine, detectors, event timing policy, the events catalog and products, and the
`orbital_dynamics.events.demo` mix task. Moved out of `orbital_core` by node E3.

Depends on: orbital_astro.

```sh
tools/gate orbital_events
cd packages/orbital_events && mix test.fast
```
