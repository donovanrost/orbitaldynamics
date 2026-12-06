# orbital_artifact

Namespace `Orbital.Artifact`.

The domain-free artifact kernel. Declares an artifact once (`Spec`) and derives its validator and JSON Schema; owns the contract behaviour and engine, canonical encoding, declared identifiers, schema export policy, file lint, safe output and the catalogue resolver. It has no domain terms and no workspace dependencies.

## Main modules

- `Orbital.Artifact.Spec`, `Orbital.Artifact.Contract`, `Orbital.Artifact.ContractRegistry`
- `Orbital.Artifact.Catalog`: aggregates the package catalogues at runtime
- `Orbital.Artifact.Encoding`: the one canonical-JSON / stable-value helper set
- `Orbital.Artifact.Identifier`, `JsonExport`, `ExportPolicy`, `FileLint`, `SafeOutput`
- `Orbital.Artifact.TestHelpers`: validate artifacts in any package's tests

## Workspace dependencies

None.

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Consumes `:artifact_catalogs`: modules implementing the catalogue behaviour; read from every loaded application by `Orbital.Artifact.Catalog`.

## Tests

```sh
tools/gate orbital_artifact
cd packages/orbital_artifact && mix test.fast
```
