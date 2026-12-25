# orbital_assurance

Namespace `Orbital.Assurance`.

Model-validation vocabulary and evidence: validation levels, tolerance policy, the validation-record registry and pure report builders (model acceptance, safety case, dependency policy). The registry owns no records; packages that own numerical models register providers.

## Main modules

- `Orbital.Assurance.ModelValidation` and its registry
- `Orbital.Assurance.ModelValidation.Provider` behaviour
- `Orbital.Assurance.Validation.ModelAcceptanceReport`, `SafetyCaseSummary`, `DependencyPolicy`

## Workspace dependencies

`orbital_artifact`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Assurance.ArtifactCatalog`, the contract modules this package owns.
- Consumes `:model_validation_providers`: modules implementing `ModelValidation.Provider`; read from every loaded application.

## Selecting claims

A standalone record can cover a finite sample. A record that declares
`refines` requires a scope and a general parent with matching implementation
and input roles. In either case the
`scope.regions` list declares exact parameter maps, limits and evidence
references. `ModelValidation.Scope.coverage/2` compares a canonical string-keyed
map to those samples. Callers supply the recorded units. Extra or missing keys
and values of another type fail coverage. Numerically equal integers and floats
match.

For application inputs, call `ModelValidation.records_for_result_set/1` before
building a model acceptance report. `ModelValidation.result_set_decisions/1`
also returns the matching region or exclusion reasons in trajectory order.
A provider can implement `validation_parameters/2` to project each trajectory.
The general record applies to empty, incomplete, failed or partly covered studies.
Explicit ids passed to `ModelAcceptanceReport.build/2` classify the named
claims without testing any application inputs. Registered maps must match the registry.

## Tests

```sh
tools/gate orbital_assurance
cd packages/orbital_assurance && mix test
```
