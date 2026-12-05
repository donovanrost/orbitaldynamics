# orbital_assurance

Namespace `Orbital.Assurance` (renames map: `refactor/renames/orbital_assurance.exs`).

Depends on: orbital_artifact. It depends on no domain package.

- `ModelValidation`: the evidence-oriented validation vocabulary, tolerance policy and record
  registry.
- `Validation.ModelAcceptanceReport`, `Validation.SafetyCaseSummary` and
  `Validation.DependencyPolicy`: pure report builders driven by a caller-supplied context.

The registry owns no records. A package that owns numerical models implements
`ModelValidation.Provider` and lists the module under `:model_validation_providers` in its
`application/0` env; the registry reads that key from every loaded application.

```sh
tools/gate orbital_assurance
cd packages/orbital_assurance && mix test.fast
```
