# Contributing

Read the root [README](README.md) first for the package map and conventions.

## Planning work

Use [GitHub Issues](https://github.com/donovanrost/orbitaldynamics/issues) for
the roadmap. For additive Rust foundation work, start with the
[Ortzi tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Ortzi+%E2%80%94+Product+development+and+scientific+foundations%22).
Follow the relevant domain epic to an open child issue and check its
discussion, dependencies and holds. Migration of existing ground
callers remains paused pending a separate decision on the
[migration tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22).
Check the domain epic and search for existing work before opening a child
issue. Record scope, prerequisites, acceptance cases and ownership there.
Mark blocking relationships explicitly. Keep the issue current as decisions
change and link verification and any follow-ups before closing. Use the
project board to view progress. Keep repository documentation focused on
architecture, implementation boundaries and reproducible evidence.

Before implementation or prototyping, trace callers, ownership, dependencies,
data flow, duplication and independent checks. Compare the current structure
with the strongest viable alternative. Record the decision, rationale,
prerequisite refactors and deferrals on the issue. Resolve prerequisites
first. Follow the [structural review and experiment rules](docs/architecture/README.md#working-on-ortzi)
before starting a new experiment.

## Reusable Rust

Use one root Cargo workspace and lock. Put the primary package
in `crates/<family>/` and real companions in
`crates/<family>/<family>-<component>/`. Match each package name to its
directory. Use the short family name for the primary and descriptive English
components for companions. Omit `orbital_` on new or reorganized libraries.
Keep unmoved flat packages under their existing names. See the
[library guide](crates/README.md).
Keep Rustler adapters in `packages/<owner>/native/` for Mix to build on demand.
Record class, Mix owner, Rust minimum and directory in [crates/members](crates/members).
Portable libraries and the dev harness library require unconditional `no_std`
and Thumb checks. Host libraries may use std. Only host libraries can take
host dependencies within the workspace. Keep harnesses out of library APIs.
Register dependency kinds and external inputs in TestPlan.
Use reviewed acyclic member paths within the package layers. External dependencies
are excluded. Rust 1.91 or later and a host linker suffice for the root workspace.
See the [inventory, admission rules and external example](docs/rust.md).

```sh
cargo build --locked --offline
cargo test --locked --offline
tools/check_rust_consumers
cargo fmt --check
cargo clippy --all-targets --locked --offline -- -D warnings
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --locked --offline
```

## Dev loop

Use the toolchain in `.tool-versions` (`mise install`). For Earth orientation, SGP4 and the conjunction kernel install Rust 1.86 or later with its platform linker. Estimation batch fits and filter updates, Astro numerical propagation, drag evidence, prepared ephemeris batches, candidate ranking and the optional gravity and illumination kernels require Rust 1.91 or later. From the repository root:

1. Edit.
2. `tools/test --jobs 1` runs the tests of the packages your changes affect versus `main`, plus their
   dependents (`--dry-run` shows the selection; `tools/test PKG` names packages; extra arguments
   after `--` go to `mix test`). Do not run every suite by hand.
3. `tools/gate --affected` compiles with warnings as errors, checks formatting, compiles the
   tests and checks the layering for the same packages (`tools/gate PKG` for one package).
4. Commit. Keep generated output, scratch notes and local databases out of the commit.

The workspace commands refresh compiled Elixir consumers when path dependencies
change. This works around [stale inferred signatures in incremental builds](https://github.com/elixir-lang/elixir/commit/3e5c396f9f).
Direct package `mix` commands bypass the check. If you switched dependencies and
back using plain Mix, remove the affected consumer's `.orbital-deps` file under
`_build/{dev,test}/lib/<app>/` and rerun the workspace command. Retire the guard
once the pinned compiler passes the same cross-application checks warm and clean.

CI checks the Rust workspace independently and runs the same two commands against the base branch, and nightly runs everything with
`:integration` tests. Details: `mix help orbital.test` and `mix help orbital.gate` in
`tools/orbital_workspace_tools`.

## Adding a package

`mix orbital.new_package orbital_name --deps orbital_a [--dev-only]` (from
`tools/orbital_workspace_tools`) creates the package and its `packages.exs` entry. Run
`HEX_OFFLINE=1 mix deps.get` in it, fill in the README (purpose, main modules, extension points,
test command), then `tools/gate orbital_name`. Allowed dependencies are declared in
`packages.exs` and layers inside a package in its `layers.exs`; `mix orbital.packages --graph` shows
the result.

## Adding a spec

Artifacts are declared once as an `Orbital.Artifact.Spec` in the package that owns them, and
registered through that package's `ArtifactCatalog`. Follow "Writing a spec" in the
[orbital_artifact README](packages/orbital_artifact/README.md#writing-a-spec). New or changed
contracts need their JSON Schema regenerated (below).

## Fixtures

Shared fixtures (study manifests, results, JSON Schemas) live in
[`packages/orbital_fixtures`](packages/orbital_fixtures/README.md) and are reached from packages
through symlinks (`tools/link_fixtures PACKAGE DIR...`). Regenerate checked-in artifacts with the
owning task, for example `mix orbital_dynamics.schema.publish` or `mix orbital.studies.run` from
`packages/orbital_dynamics`; the commands, including `--run-id` and `--generated-at` for stable
identities, are in the [orbital_dynamics README](packages/orbital_dynamics/README.md). Review the
diff of regenerated fixtures before committing.

## Tests

- Tests are `async: true` unless they share global state.
- No network access. Tests that need distribution or external tools (Orekit truth data, EXLA, a
  running node) are tagged `:integration`; `mix test` excludes that tag and the nightly CI run
  includes it (`tools/test --all -- --include integration`).
- Keep fixtures small and deterministic; use fixed seeds, epochs and run ids.
