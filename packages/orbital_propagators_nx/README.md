# orbital_propagators_nx

Namespace `Orbital.PropagatorsNx`.

Nx and EXLA backed propagators: batched two-body and J2 propagation, with compiled kernels. EXLA is an optional dependency; the top package lists it so it is built.

## Main modules

- `Orbital.PropagatorsNx.TwoBodyNx`, `TwoBodyNxCompiled`
- `Orbital.PropagatorsNx.TwoBodyExlaCpu`, `J2ExlaCpu`

## Workspace dependencies

`orbital_assurance`, `orbital_astro`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:propagator_backends`: the Nx/EXLA backend descriptors.
- Provides `:model_validation_providers`: `Orbital.PropagatorsNx.NxValidationRecords`.

## Tests

```sh
tools/gate orbital_propagators_nx
cd packages/orbital_propagators_nx && mix test.fast
```
