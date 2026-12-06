# orbital_cadence

Namespace `Orbital.Cadence`.

A thin adapter for the Cadence scheduler over the generic scheduler-handoff manifest built by `orbital_review`: the read-only adapter behaviour, consumer conformance dry-runs and finite outer admission of whole inputs. `provider: "cadence"` is data, not a special case of the review layer.

## Main modules

- `Orbital.Cadence`
- `Orbital.Cadence.Adapter` behaviour
- `Orbital.Cadence.ConsumerConformance`, `Orbital.Cadence.OuterAdmission`

## Workspace dependencies

`orbital_review`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

None registered or consumed.

## Tests

```sh
tools/gate orbital_cadence
cd packages/orbital_cadence && mix test.fast
```
