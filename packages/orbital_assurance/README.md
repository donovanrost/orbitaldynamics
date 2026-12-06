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

## Tests

```sh
tools/gate orbital_assurance
cd packages/orbital_assurance && mix test.fast
```
