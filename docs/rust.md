# Rust builds and ownership

Run these commands at the repository root. The [virtual workspace](../Cargo.toml)
contains the portable attitude controller, experimental orbit navigator and host shadow decision. It requires a host linker and Rust
1.91.0 or later. No Erlang, Rustler, registry cache or network is needed after
toolchain installation.

```sh
cargo tree --locked --offline
cargo build --locked --offline
cargo test --locked --offline
cargo test --release --locked --offline
cargo fmt --check
cargo clippy --all-targets --locked --offline -- -D warnings
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps --locked --offline
```

CI tests the minimum and 1.100.0. Use 1.100.0 with rustfmt and Clippy for
the same lint results as CI. Newer versions may add warnings. No root toolchain
or Cargo configuration overrides the compiler selected by Mix developers.
For the optional release links on the pinned toolchain, run

```sh
rustup target add thumbv7em-none-eabihf
tools/check_control_target
```

This links a probe and replay for each Cortex-M profile under
`target/control_target`. A reachable panic calls an undefined symbol and there
is no allocator. The [target trial](../packages/orbital_attitude/docs/target_trial.md)
also audits the images and runs the replays in an emulator. Host and link checks
alone establish neither timing nor flight suitability.

## Crate inventory

Paths below are relative to `packages/orbital_<owner>/native/` except for the
two marked `dev/` paths, relative to the package. Dependencies list direct local
edges by directory. Rust versions are declared minima. A dash means none declared.
The release profile is Cargo's default unless marked **thin** (thin LTO, one
codegen unit) or **target** (fat LTO, one codegen unit, abort on panic).

| Owner | Directory | Build | Rust | Profile | Local dependencies |
| --- | --- | --- | --- | --- | --- |
| resources | shadow_observation | Member | 1.91 | default (test opt-level 2) | — |
| estimation | navigation | Member | 1.91 | default | — |
| attitude | control | Member | 1.91 | default | — |
| attitude | control_target | Harness | — | target | control (build and runtime) |
| attitude | dynamics | Mix | 1.91 | thin | control, astro/trajectory |
| astro | earth_orientation | Mix | 1.86 | thin | orientation |
| astro | orientation | Pure | 1.86 | default | — |
| astro | j2 | Pure | 1.91 | default | — |
| astro | trajectory | Pure | 1.91 | default | orientation, j2 |
| astro | trajectory_nif | Rustler library | 1.91 | default | trajectory |
| astro | gravity_field | Optional | 1.91 | default | — |
| astro | j2_batch | Optional | 1.91 | default | j2 |
| astro | msis | Optional | 1.91 | default | — |
| astro | ocean_loading | Optional | 1.91 | default | — |
| bench | dev/variational_rhs | Dev NIF | — | default | — |
| conjunction | pc3d | Mix | 1.86 | thin | — |
| contacts | network | Mix | 1.91 | default | — |
| coverage | coverage | Optional | 1.91 | default | astro/trajectory |
| events | crosslink | Mix | 1.91 | default | — |
| link | dev/wave_optics | Dev experiment | 1.91 | default (test opt-level 2) | — |
| link | optical | Mix | 1.91 | default | — |
| mission_analysis | platform | Optional | 1.91 | default | astro/trajectory, astro/trajectory_nif |
| radiation | radiation | Mix | 1.86 | thin | — |
| reflector | illumination | Optional | 1.91 | default | astro/trajectory, astro/trajectory_nif |
| sgp4 | sgp4 | Mix | 1.86 | thin | — |

Only members use the root lock and root `target/`. Every excluded crate
commits a sibling lock for direct builds. A path dependency uses the invoking
root's lock, profile and output directory. Changing a dependency can require
updating several locks. Check each consumer with `cargo build --locked --release
--manifest-path PATH` after provisioning its dependencies.

- Mix compilers use [the NIF helper](../tools/build_rust_nif) with a distinct
  `_build/cargo/<directory>` per build root, or `$MIX_BUILD_PATH/cargo/<directory>`
  under an explicit override. They install changed bytes under the app's
  `priv/`. Each compiler cleans only its own Cargo directory. Each BEAM worker
  still loads its local adapter.
- Optional Rustler kernels use their own `build` script and local `target/release`.
  Pure libraries and the Rustler library build in the caller's tree or local
  `target/` when invoked directly. Dev experiments use local `target/`.
  Mix does not clean these outputs.
- The harness emits a Thumb linker script and has a target-only entry point.
  Keeping its release profile separate preserves host workspace commands.
  The full trial uses the attitude package's `_build/cargo/target-trial`.
  [Cargo profiles](https://doc.rust-lang.org/cargo/reference/profiles.html)
  are owned by the invoking workspace root.

## Selection and expansion

`tools/test --jobs 1` and `tools/gate --affected` select the portable workspace
for member edits, external replay fixtures and root Cargo files. They also select
the owning package and its dependents. Naming attitude, resources or estimation includes Cargo.
The [shadow decision](../packages/orbital_resources/docs/shadow_decision_contract.md)
has no dependencies or Mix compiler. Its host tests use the resources replay
fixture. Removing the member, lock and selection entries and replay tests
leaves the ground APIs intact. Navigation has no path edges
or Mix compiler. Its offline tests read the sequential PV reference and local
fixtures. Its [math profile](../packages/orbital_estimation/docs/navigation_contract.md)
requires a correctly rounded host square root. Removing the member, selection
entries and lock entry leaves ground estimation unchanged. Arguments
after `--` go only to Mix. Use `tools/test --jobs 1 tools` to check the inventory.
The [audit](../tools/orbital_workspace_tools/test/orbital/workspace/cargo_test.exs)
uses Cargo metadata on manifest changes to check that every cross-package path
edge is covered by both Mix dependency discovery and the package registry.
This keeps subprocesses out of ordinary selection. CI checks Rust independently
on every run. Mix caches include architecture, toolchain and Cargo inputs.

To admit a member, identify its owning package and document the path edges and
layer review. Keep Rustler, hardware, clocks, mutable global state, scheduling and
worker pools outside. Require locked offline host builds and tests at its declared
minimum, the pinned lint and documentation checks, and compatible root profiles.
State the numerical profile, review implementations of non-basic math functions
and demonstrate the promised [reproducibility](feature_set/shared_rust_and_flight.md#numerical-identity).
Review the empty dependency allowlist before adding any dependency. Registry
dependencies need a reproducible offline source plan. Update members, exclusions,
the root lock, this table, TestPlan's owners and external inputs, and selection
tests together. Remove the member's obsolete lock. Recheck all independent
consumer locks, exact fixtures, build costs and clean isolation.

Consider orientation and j2 next after auditing their target assumptions. Preserve
orientation's 1.86 floor for its existing callers. Then assess trajectory. Defer
wave_optics until rustfft is available offline and its test optimization can be
scoped to the package. Keep adapters, optional kernels and target runtimes separate.
Reconsider sharing their outputs only with measured savings and independent clean
ownership.

## Migration evidence and rollback

Median seconds across three runs on Apple M1 Pro, macOS 26.6.2, Rust 1.100.0.
Clean Cargo runs used fresh output directories. Attitude used `mix clean` with
dependencies present, then `mix compile --warnings-as-errors` twice.

| Operation | Clean | Warm |
| --- | ---: | ---: |
| Workspace tests | 2.293 | 0.253 |
| Clippy | 0.372 | 0.061 |
| Documentation | 0.155 | 0.028 |
| Four target links | 4.634 | 0.105 |
| Attitude Mix compile | 7.11 | 0.62 |
| Dynamics then coverage, separate release directories | 9.746 | 0.065 |
| Same pair, shared directory | 9.675 | 0.066 |

The small clean difference and equal warm cost do not justify shared cleanup.
Changing shared build flags to `-Cdebuginfo=1` took 10.673 seconds for the pair.
Cleaning attitude preserved the standalone, Earth orientation and network outputs.
Rebuilding reproduced the original dynamics library and all four target images
at matching paths. Exact ground fixtures and host and emulated replays passed.
These observations are specific to this build.

To roll back, revert workspace membership, move the lock back to control, remove
the root target ignore and restore the ExUnit Cargo wrapper. Revert Cargo selection,
the audit, the Rust CI job and the Mix toolchain and cache changes together.
Rerun exact attitude tests and the target trial. No adapter or fixture migration
is required.
