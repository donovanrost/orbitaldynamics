# Rust builds and ownership

Run these commands at the repository root. The [virtual workspace](../Cargo.toml)
contains the portable attitude controller and wheel simulator, experimental orbit navigator, host
shadow decision, shared estimate tag and bench observation replay. It requires a host linker and Rust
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

## Use from another Cargo project

Add a dependency to your own manifest. Substitute the repository URL and
a full commit ID available from that repository.

```toml
[dependencies]
orbital_attitude_control = { git = "<repository URL>", rev = "<commit>" }
```

[Cargo finds the package by name](https://doc.rust-lang.org/cargo/reference/specifying-dependencies.html#specifying-dependencies-from-git-repositories)
in the checkout. The controller has no runtime dependencies. Its
[development dependency](https://doc.rust-lang.org/cargo/reference/specifying-dependencies.html#development-dependencies)
on the wheel simulator stays with its tests. Try the [one-wheel example](../examples/attitude_control_consumer/src/main.rs)
as your `src/main.rs`. It checks the first sample of the [rating fixture](../packages/orbital_attitude/test/fixtures/dynamics_baseline/rated.json)
including the 0.05 N m request, 0.04 N m limit and opposite body reaction.
Run `cargo run` to provision the checkout and commit your application's
`Cargo.lock`. To upgrade, change `rev`, run `cargo update -p orbital_attitude_control`
and review the lock and replay results.

From this repository run `tools/check_control_consumer` to test current sources
by path offline. Run `tools/check_control_consumer --git` to test committed HEAD.
Both create an independent temporary project from the [manifest template](../examples/attitude_control_consumer/Cargo.toml.in)
and example. Git mode first fetches from the local checkout by file URL using the Git CLI.
Use a full checkout to avoid shallow ref rejections.
Both check the locked offline tree contains only the application and controller,
then run the sample. No remote push, registry cache or Mix installation is needed.

## Crate inventory

The first five rows link to reusable library entry points under `crates/`.
All other directories are relative to `packages/orbital_<owner>/native/` except
`dev/` paths, relative to the package. Local dependencies use short names.
Rust versions are declared minima. A dash means none declared.
The release profile is Cargo's default unless marked **thin** (thin LTO, one
codegen unit) or **target** (fat LTO, one codegen unit, abort on panic).

| Owner | Directory | Build | Rust | Profile | Local dependencies |
| --- | --- | --- | --- | --- | --- |
| foundation | [orbital_foundation_estimate_tag](../crates/orbital_foundation_estimate_tag/src/lib.rs) | Member | 1.91 | default | — |
| resources | [orbital_resources_shadow_observation](../crates/orbital_resources_shadow_observation/src/lib.rs) | Member | 1.91 | default (test opt-level 2) | foundation/estimate_tag |
| estimation | [orbital_estimation_navigation](../crates/orbital_estimation_navigation/src/lib.rs) | Member | 1.91 | default | foundation/estimate_tag |
| attitude | [orbital_attitude_wheel_plant](../crates/orbital_attitude_wheel_plant/src/lib.rs) | Member | 1.91 | default | — |
| attitude | [orbital_attitude_control](../crates/orbital_attitude_control/src/lib.rs) | Member | 1.91 | default | wheel_plant (dev) |
| bench | observation | Dev member | 1.91 | default | attitude/control, attitude/wheel_plant, estimation/navigation, foundation/estimate_tag, resources/shadow_observation |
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
  still loads its local adapter. In an earlier dynamics and coverage trial,
  separate directories took 9.746 s clean versus 9.675 s shared. Both took
  0.065 s warm, so sharing offered no warm benefit.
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

`tools/test --jobs 1` and `tools/gate --affected` follow reviewed paths in
[TestPlan](../tools/orbital_workspace_tools/lib/orbital/workspace/test_plan.ex)
from a changed member to its consumers. They select Cargo, Mix entry points
(control, wheel plant, navigation, shadow observation and bench replay), downstream adapters and the
Mix dependents of selected packages. For example, an estimate tag edit reaches
estimation and resources without expanding all of foundation. Root Cargo
files select all entry points. External replay inputs retain their supplying
package. Naming any member owner, including foundation, selects Cargo and
the usual Mix closure. Arguments after `--` go only to Mix.
The Cargo unit runs [workspace tests and the path consumer](../tools/test_rust).
Edits to the external example also select that unit.

Keep shared inputs with their suppliers. Control tests and the Thumb build read
attitude's `test/fixtures/dynamics_baseline`. The Thumb build also reads control's
test support and closed-loop tape, and the replay uses its policy and reader.
Navigation tests include the sequential PV reference under evidence. Navigation's
Taylor generator and the bench recorder read estimation's `test/fixtures/full_force_pv.csv`.
Shadow tests include the resources replay under `test/fixtures/shadow_observation`.
Register each external fixture and its readers in TestPlan. The target's build
and runtime edges already cover its control sources.

Both [navigation](../packages/orbital_estimation/docs/navigation_contract.md)
and [shadow observation](../packages/orbital_resources/docs/shadow_decision_contract.md)
use the integer-only [estimate tag](../packages/orbital_foundation/README.md#portable-estimate-tag).
Foundation owns time and state and is below both packages. Neither consumer
may depend on the other. Neither has a Mix compiler. Resources tests invoke
the host replay binary. Navigation tests read the sequential PV reference
and local fixtures and require a correctly rounded host square root.

The [observation experiment](../packages/orbital_bench/dev/observation.md) belongs
in dev-only bench. Its existing Mix closure reaches attitude, estimation and
foundation directly and resources through studies. Estimation study cannot
reach attitude. All five portable paths end in lower packages.
The host recorder and controller tests use the four-wheel plant. Its fixed arrays and
caller-supplied square root require no allocator. Plant edits select the full
portable tests and both attitude and bench through the entry points. The no_std
caller takes explicit messages and a host-supplied square root. Recording,
file access and the packet port stay in host code. No Mix compiler is added.

Run `tools/test --jobs 1 tools` for the [audit](../tools/orbital_workspace_tools/test/orbital/workspace/cargo_test.exs).
Manifest, lock and member library root changes select it automatically.
The audit compares Cargo metadata for every dependency kind and target
against the reviewed members and directed path pairs, including paths
from excluded callers into members. Each cross-package path must satisfy
both the registry and Mix reachability. Declare each dependency kind separately, including
both target edges to control. Reject cycles and stale entries. Members may
depend only on other members via reviewed unconditional paths without features.
The controller uses the wheel plant only as a development dependency. A change
to a normal dependency requires separate review. Registry, Git, Rustler,
optional, target-specific and build dependencies are excluded from members.

Keep an unconditional `#![no_std]` in each member's `src/lib.rs`. Host tests
and binaries may use std. Build scripts and procedural macros are excluded.
The source check alone cannot detect all linkage to std. Pinned CI also runs
`cargo check --workspace --lib --locked --offline --target thumbv7em-none-eabihf`.
This checks compilation only. No target installation is required for the
ordinary host gate.

To admit a reusable member, create `crates/<Cargo package name>/Cargo.toml`
and `src/lib.rs`. Prefix the name with its registered Mix owner and an underscore.
List the member explicitly in the root manifest and document its path edges and
layer review. Keep Rustler, hardware, clocks, mutable global state, scheduling and
worker pools outside. Require locked offline host builds and tests at its declared
minimum, the pinned lint and documentation checks, and compatible root profiles.
State the numerical profile, review implementations of non-basic math functions
and demonstrate the promised [reproducibility](feature_set/shared_rust_and_flight.md#numerical-identity).
Update members, exclusions, the root lock, this table, TestPlan's owners,
reviewed paths, entry points and external inputs, and selection
tests together. Remove the member's obsolete lock. Recheck all independent
consumer locks, exact fixtures, build costs and clean isolation.

### Exclusions

Orientation uses host sine and cosine, j2 uses `powf`, and trajectory uses
`asin` and both libraries. Review host math agreement with the BEAM and target
math profiles before admission. Preserve orientation's 1.86 floor. The wave
optics experiment needs rustfft and separate test optimization. Keep Rustler
adapters, optional kernels, the variational experiment and the target runtime
in their own build roots. The bench harness remains a workspace member for
offline replay. Its recorder, port and fixtures stay with the experiment.

## Migration evidence and rollback

Median wall time in seconds across three runs before and after moving five
libraries to `crates/` on an Apple M1 Pro, macOS 26.6.2, Rust 1.100.0.
Each clean Cargo run used a fresh output directory. For attitude, dependencies
were present. Each `mix clean` was followed by two `mix compile --warnings-as-errors`
runs.

| Operation | Before clean | After clean | Before warm | After warm |
| --- | ---: | ---: | ---: | ---: |
| Workspace tests | 12.085 | 13.219 | 2.498 | 2.571 |
| Clippy | 1.386 | 1.387 | 0.069 | 0.081 |
| Documentation | 0.678 | 0.683 | 0.059 | 0.063 |
| Four target links | 5.033 | 6.015 | 0.123 | 0.109 |
| Attitude Mix compile | 7.420 | 7.373 | 0.671 | 0.619 |

Clean target links varied from 5.027 to 7.721 seconds after the move.
A second series of three clean links had a median of 5.080 seconds.
Warm link and Clippy differences were at most 14 ms. These samples establish
local costs only. The four raw target images matched byte for byte after
removing ELF metadata. Both emulated profiles replayed 433 rows exactly.
Moving the controller changed its crate hash in mangled symbols. The
dynamics library retained all 729 demangled text symbols and the same text
size, with different link order and branch offsets. Editing the core changed the installed library on the next Mix
compile. Restoring the source reproduced the post-move bytes. Cleaning
attitude preserved the standalone and Earth orientation outputs.

To roll back, revert the layout, consumer checks, selection and documentation
together. This restores the package-local member paths and previous root lock.
Rebuild the adapters and rerun the affected tests and target trial. Keep
workers on matching builds. No fixture or API migration is required.
