# orbital_reflector

Namespace `Orbital.Reflector`.

A specular-reflection payload plugin for `orbital_mission_analysis`: the illumination model, the reflected-beam path check and its interval proofs. The engine never names these modules; manifests select them.

## Main modules

- `Orbital.Reflector.Models.Illumination`
- `Orbital.Reflector.Path.Checks.ReflectedBeam`
- `Orbital.Reflector.Path.BeamIntervals`
- `Orbital.Reflector.Path.Native` for compact Earth-limb and blocked-mode samples

## Optional native path checks

Build the path library with Rust 1.91 or later. From the repository root run

```sh
packages/orbital_reflector/native/path/build
tools/test orbital_reflector --only-changed --jobs 1 -- --include integration test/orbital/reflector/path/native_test.exs
```

Load `native/path/target/release/liborbital_path` through `Orbital.Reflector.Path.Native.load!/1`
before requesting native checks. This library has its own ABI and does not load the illumination
kernel. See the [attitude guide](../orbital_mission_analysis/docs/mission_planning/attitude_planning.md)
for eligibility, accounting and scalar replay.

## Workspace dependencies

`orbital_mission_analysis`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

The application registers `Models.Illumination` in `:mission_models` and `Path.Checks.ReflectedBeam` in `:mission_path_checks`. The illumination discovery adapter owns darkness bounds, coarse rejection and optional native search.

## Tests

```sh
tools/gate orbital_reflector
cd packages/orbital_reflector && mix test
```
