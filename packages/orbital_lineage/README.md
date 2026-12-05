# orbital_lineage

Namespace `Orbital.Lineage`. Depends on: orbital_artifact.

The generic engine behind the campaign evidence stages: how the reports of an upstream family are
collected, summarised, projected, turned into risks, branches, review rows and handoff rows. A family
is described as data by the application that owns it; this package knows no family. See
`refactor/LINEAGE_GUIDE.md` and the `Orbital.Lineage` moduledoc.

```sh
tools/gate orbital_lineage
cd packages/orbital_lineage && mix test
```
