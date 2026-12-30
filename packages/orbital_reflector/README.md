# orbital_reflector

Namespace `Orbital.Reflector`.

The mirror normal follows the Sun and site bisector. The reflected-beam rule uses the physical `mirror_normal_body` during activities, slews and holds. It must match payload +Z mapped back through the declared body-to-payload mount.

A specular-reflection payload plugin for `orbital_mission_analysis`: the illumination model, the reflected-beam path check and its interval proofs. The engine never names these modules; manifests select them.

## Main modules

- `Orbital.Reflector.Models.Illumination`
- `Orbital.Reflector.Path.Checks.ReflectedBeam`
- `Orbital.Reflector.Path.BeamIntervals`

See the [site model and request example](../orbital_mission_analysis/docs/mission_planning/reference_missions.md#illumination) for beam bias, disk overlap and summed delivery.

## Native discovery

The [standalone UTC example](../../examples/platform_illumination_consumer/README.md)
exercises the host libraries independently of the optional binding. See the
[calculation contracts and rollback](../../docs/rust.md#reflector-and-stationary-holds).

Build `packages/orbital_reflector/native/illumination/build` from the repository
root with Rust 1.91 or later. Load the absolute path to
`native/illumination/target/release/liborbital_illumination` with
`Orbital.Reflector.Models.Illumination.Native.load!/1` on each discovery worker.
ABI 9 reads the astro trajectory directly for screening and search.
Search consumes the packed ground report. Sizing queries positions on
[phased EME2000 arcs](../../docs/rust.md#orbit-queries) in local seconds.
The last knot remains excluded.
[Native replay](../orbital_mission_analysis/README.md#native-replay) provides
Earth-limb checks and contacts independently. The reflected-beam rule supplies
its fixed-mode verdict through `hold_verdict/3`.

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
