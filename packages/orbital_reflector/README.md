# orbital_reflector

A specular-reflection payload plugin for `orbital_mission_analysis`: `Models.Illumination`, the
`Path.Checks.ReflectedBeam` check and its `Path.BeamIntervals` interval proofs. The engine never
names these modules; the reference app selects them in its manifests, and the check contributes
its proofs through the optional `Path.Check.interval_proofs/4` callback.

Namespace after the rename barrier: `Orbital.Reflector`. Depends on: orbital_mission_analysis,
nothing else directly (foundation, astro and events arrive transitively).

```sh
tools/gate orbital_reflector
cd packages/orbital_reflector && mix test.fast
```
