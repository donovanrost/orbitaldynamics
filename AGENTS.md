# Agent instructions

Orientation: [README.md](README.md) (package map, conventions). The human workflow is in
[CONTRIBUTING.md](CONTRIBUTING.md); this file only adds rules for coding agents.

## Product direction

GitHub Issues is the source of truth for the roadmap. Start with the
[Ortzi tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Ortzi+%E2%80%94+Product+development+and+scientific+foundations%22)
and [development guide](docs/architecture/README.md#working-on-ortzi).
Additive Rust development is active for the portable foundations, shared
point-mass law and standalone host orbit SDK. Keep existing ground callers
and APIs unchanged. Migration stays paused pending a separate decision on the
[engineering migration tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22).
Follow the domain epic to an open child issue. Read its current scope, comments,
blockers and holds before selecting work. Check for duplicates and record
missing work under the responsible epic before implementation. Use GitHub
dependencies for prerequisites. Record the structural review, changes of scope
and verification on the issue. Link remaining work before closing it. Keep
the project board in sync with the issues.

Use the [architecture and verification guide](docs/feature_set/recommended_roadmap.md)
and [engineering inventory](docs/feature_set/engineering_inventory.md) for
technical context. During transition planning, distinguish migrating Elixir
calculations to reusable Rust from extracting Rust from package-local adapters.
Track them separately. Identify the current caller, intended Rust owner, remaining OTP
responsibilities and standalone acceptance case. Update the inventory as
boundaries change. Choose GNC research only when it advances or tests this
architecture. Check the tracker and explicit holds before resuming any study.
Eligibility alone does not restart research. Keep the moving tracking study
paused and preserve unfinished work. Combined replay requires the tracking
bound and changing-field camera study to pass at common uncertainties.
Simulation and shadow decisions confer no operational authority.

Keep distributed execution, supervision, concurrency, workflows, persistence
and public ground APIs in Elixir/OTP. Keep Phoenix focused on presentation.
Preserve independent verification, artifact identity and retry/resume behavior.
Read the [shared Rust and flight decision](docs/feature_set/shared_rust_and_flight.md)
before changing numerical kernels, distribution, GNC or autonomy. Keep simulation
truth out of decisions. Keep reusable Rust independent of hardware, workers
and execution topology. Update the decision and package guidance when changing
a boundary. Treat proposed flight capabilities as research.

## Reusable Rust

Apply the [scientific API requirements](docs/rust_foundations.md#scientific-api-requirements)
when designing or revising engineering interfaces. Show a simple typed call
with default arithmetic and explain how advanced callers reuse the same
physics. Record supported numerical representations, physical invariants
and failure cases in the structural review.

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
Keep attitude simulation host-only. Check its external consumer and the
[matched ground replay](packages/orbital_attitude/docs/dynamics_baseline.md#reproduce-the-traces)
when changing the simulator or its adapter.
Register dependency kinds and external inputs in TestPlan. When changing static gravity,
build the optional adapter and exercise the native and Elixir references as described in
[the gravity checks](docs/rust.md#static-gravity).
For SGP4, preserve both notices and the Vallado operation order. Check the
[host example and independent adapter](docs/rust.md#host-sgp4) on Rust 1.86.
Use reviewed acyclic member paths within the package layers. The current audit
excludes external dependencies from members. When adoption warrants an
experiment under the rules below, evaluate candidates in isolation. Review
the dependency policy before changing the workspace.
Rust 1.91 or later and a host linker suffice for the root workspace.
See the [inventory, admission rules and external example](docs/rust.md).

```sh
cargo build --locked --offline
cargo test --locked --offline
tools/check_rust_consumers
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

- Before implementation or prototyping, trace actual callers, ownership, dependencies, data flow,
  duplicated logic and independent checks. Compare the current structure with the strongest viable
  alternative, including adoption and interoperability. Record the choice and rationale on the
  issue, separating prerequisites, changes needed now and deferrals. If no prior refactor is
  needed, explain why. Resolve prerequisites first. Revisit the decision if new evidence or a
  rebase changes the assumptions. At review, confirm the intended structure and report remaining
  debt. Preserve independent verification. Favor maintainable ownership and reuse over speed of
  delivery.
- Start a new experiment only if an unresolved question could materially change a specific
  implementation decision, after recording the decision, options, distinguishing test case and
  stopping criterion on the issue.
- Run `tools/test`, never the full suites. Run one `mix test` at a time; memory is limited.
- Finish `tools/gate --affected` clean before reporting work done.
- Do not commit generated junk (`_build`, `deps`, `tmp/`, databases, logs) or scratch notes and
  reports. Put no node, ticket or milestone ids in code comments or docs.
- Respect the layering in `packages.exs` and each package's `layers.exs`; do not add a dependency
  to make something compile.
- Docs that tests read (`docs/`, the orbital_dynamics README) are checked by tests; update links when
  you move files.
- `apps/orbital_workbench/AGENTS.md` holds the Phoenix rules for that app.
