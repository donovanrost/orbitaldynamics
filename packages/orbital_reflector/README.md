# orbital_reflector

Namespace `Orbital.Reflector`.

A specular-reflection payload plugin for `orbital_mission_analysis`: the illumination model, the reflected-beam path check and its interval proofs. The engine never names these modules; manifests select them.

## Main modules

- `Orbital.Reflector.Models.Illumination`
- `Orbital.Reflector.Path.Checks.ReflectedBeam`
- `Orbital.Reflector.Path.BeamIntervals`

## Workspace dependencies

`orbital_mission_analysis`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

None registered or consumed.

## Tests

```sh
tools/gate orbital_reflector
cd packages/orbital_reflector && mix test.fast
```
