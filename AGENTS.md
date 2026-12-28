# Agent instructions

Orientation: [README.md](README.md) (package map, conventions). The human workflow is in
[CONTRIBUTING.md](CONTRIBUTING.md); this file only adds rules for coding agents.

## Product direction

Read [the shared Rust and flight decision](docs/feature_set/shared_rust_and_flight.md)
before planning or changing numerical kernels, distributed execution, GNC or autonomy.
Keep distributed ground execution under Elixir/OTP. Keep reusable Rust independent of
Rustler, hardware and the execution topology. Existing ground contracts stay supported.
Use the linked GitHub tracker for sequencing and acceptance criteria. Treat proposed
flight capabilities as research until the documented evidence supports stronger claims.
Update the decision and relevant package docs if an implementation changes the boundary.

## Portable Rust

The attitude package owns the portable controller. Rust 1.91 or later and a
host linker suffice for the root workspace. Mix owns its native adapters.
Require an owning package, compatible profiles and locked offline tests.
Portable dependencies must be reviewed, acyclic paths to other members
within the package layers. External dependencies are excluded. See the [crate inventory and
admission checks](docs/rust.md) for toolchains, exclusions and target links.

```sh
cargo build --locked --offline
cargo test --locked --offline
cargo fmt --check
cargo clippy --all-targets --locked --offline -- -D warnings
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --locked --offline
```

## Commands (from the repository root)

```sh
tools/test --jobs 1        # tests of the packages affected versus main (+ dependents); --dry-run to preview
tools/test --jobs 1 PKG    # a named package; `-- <args>` passes arguments to mix test
tools/gate --affected      # warnings-as-errors compile, format, test-compile, layer checks
```

## Rules

- Run `tools/test`, never the full suites. Run one `mix test` at a time; memory is limited.
- Finish `tools/gate --affected` clean before reporting work done.
- Do not commit generated junk (`_build`, `deps`, `tmp/`, databases, logs) or scratch notes and
  reports. Put no node, ticket or milestone ids in code comments or docs.
- Respect the layering in `packages.exs` and each package's `layers.exs`; do not add a dependency
  to make something compile.
- Docs that tests read (`docs/`, the orbital_dynamics README) are checked by tests; update links when
  you move files.
- `apps/orbital_workbench/AGENTS.md` holds the Phoenix rules for that app.
