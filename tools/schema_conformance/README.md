# Offline schema checks

Provision once with Node 24 or newer, pnpm 11.22.0, uv and Python 3.11 or newer.
Run these commands in this directory with package registry access.

```sh
pnpm install --frozen-lockfile --ignore-scripts
uv run --no-project --with jsonschema==4.26.0 --with google-re2==1.1.20261208 python -I -c 'import jsonschema, re2'
```

From the repository root run `tools/schema_conformance/run` offline. The affected
gate runs it for distribution or harness changes. Missing dependencies fail the check.

Both validators load all documents, check file-backed artifact examples from the
evidence registry and [additional fixtures](examples.json), and reject the
[mutations](negatives.json) at the specified paths. The [exceptions](uncovered.json)
record contracts with observations but no checked-in instance. Replace an exception
with an example when a fixture becomes available. [Token vectors](tokens.json)
cover every distinct pattern. The Python check uses RE2 for final-LF mutations.
See the [publication policy](../../docs/schema_compatibility.md).
