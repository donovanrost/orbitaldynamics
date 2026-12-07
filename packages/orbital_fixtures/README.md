# orbital_fixtures

Namespace `Orbital.Fixtures`. Dev/test only: depend on it with `only: [:dev, :test]` (or just link
the directories, see below). Depends on nothing in the workspace.

Owns the checked-in fixtures shared by docs, the oracle, golden tests and the tests of many packages:

- `studies/`: example study manifests and campaign requests;
- `study_results/`: regenerated results and other artifact fixtures;
- `schemas/`: the exported JSON Schemas.

## Reading them from a package

Each package whose tests read `study_results/x.json`, `studies/x.json` or `schemas/x.json` by relative
path has a symlink of that name in its root:

```sh
# from the repository root (creates and stages the links):
refactor/scripts/P5a/link_fixtures.sh orbital_replanning study_results studies
```

`packages/orbital_dynamics` has all three, so the commands in its README work unchanged and write
through to this package. `mix test` here checks that every link resolves and that no package keeps
a copy. Code that needs an absolute path calls `Orbital.Fixtures.path/1`.

```sh
tools/gate orbital_fixtures
cd packages/orbital_fixtures && mix test.fast
```
