# Rust builds and ownership

Run these commands at the repository root. The [virtual workspace](../Cargo.toml)
contains five portable libraries, three host astronomy libraries and a bench
observation harness. It requires a host linker and Rust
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

CI tests the workspace on 1.91.0 and 1.100.0. It also runs
`cargo test -p orbital_orientation --locked --offline` on 1.86.0 to preserve
the independent Earth orientation caller's minimum. Use 1.100.0 with rustfmt and Clippy for
the same lint results as CI. Newer versions may add warnings. No root toolchain
or Cargo configuration overrides the compiler selected by Mix developers.
For the optional release links on the pinned toolchain, run

```sh
rustup target add thumbv7em-none-eabihf
tools/check_portable_targets
tools/check_control_target
```

The first helper checks all portable libraries and the harness library.
The second links a probe and replay for each Cortex-M profile under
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

For the [host example](../examples/astro_consumer/src/main.rs), use this
dependency section with the same full revision for each package.

```toml
[dependencies]
orbital_orientation = { git = "<repository URL>", rev = "<commit>" }
orbital_j2 = { git = "<repository URL>", rev = "<commit>" }
orbital_trajectory = { git = "<repository URL>", rev = "<commit>" }
```

- `era` takes elapsed seconds from J2000 and a UT1 correction in seconds.
  With UT1 supplied directly, use zero correction. The example checks the
  rotation angle in radians and the celestial and polar matrices against
  [ERFA test values](https://github.com/liberfa/erfa/blob/master/src/t_erfa_c.c)
  within ERFA's published tolerances (1e-16 for off-diagonal polar terms,
  1e-12 elsewhere). Supply finite angles in radians and valid pole coordinates.
- `State::advance` updates inertial position (km), velocity (km/s) and time
  (s). Supply a positive maximum step, forward duration, μ in km³/s² and
  1.5 J₂ μ R² in km⁵/s². Discard the state on false (no progress or
  nonfinite result). The example disables J₂ and checks a quarter orbit
  against circular motion within 1e-8 of orbital radius and speed.
- `geometry` takes body-centred inertial spacecraft and Sun positions and
  the Sun and body radii, all in km. Invalid depth or distances yield
  `None`. The example checks full sunlight, total eclipse and an annular
  eclipse with three quarters of the angular disk visible.

Run `tools/check_rust_consumers` for offline path dependencies or
`tools/check_rust_consumers --git` for committed HEAD in a full checkout.
The [helper](../tools/check_rust_consumers) builds separate temporary projects
and locks with one fresh cache. Git mode provisions it from a local file URL
using the Git CLI. Both modes check each locked offline tree and run both
examples. The controller example resolves only the controller. The host
example resolves only the three astronomy libraries. Neither needs Mix,
Erlang, Rustler, a registry cache or a remote push.

## Crate inventory

The first eight rows link to reusable library entry points under `crates/`.
All other directories are relative to `packages/orbital_<owner>/native/` except
`dev/` paths, relative to the package. Local dependencies use short names.
Rust versions are declared minima. A dash means none declared.
The release profile is Cargo's default unless marked **thin** (thin LTO, one
codegen unit) or **target** (fat LTO, one codegen unit, abort on panic).

| Owner | Directory | Class or build | Rust | Profile | Local dependencies |
| --- | --- | --- | --- | --- | --- |
| foundation | [orbital_foundation_estimate_tag](../crates/orbital_foundation_estimate_tag/src/lib.rs) | Portable | 1.91 | default | — |
| resources | [orbital_resources_shadow_observation](../crates/orbital_resources_shadow_observation/src/lib.rs) | Portable | 1.91 | default (test opt-level 2) | foundation/estimate_tag |
| estimation | [orbital_estimation_navigation](../crates/orbital_estimation_navigation/src/lib.rs) | Portable | 1.91 | default | foundation/estimate_tag |
| attitude | [orbital_attitude_wheel_plant](../crates/orbital_attitude_wheel_plant/src/lib.rs) | Portable | 1.91 | default | — |
| attitude | [orbital_attitude_control](../crates/orbital_attitude_control/src/lib.rs) | Portable | 1.91 | default | wheel_plant (dev) |
| astro | [orbital_orientation](../crates/orbital_orientation/src/lib.rs) | Host | 1.86 | default | — |
| astro | [orbital_j2](../crates/orbital_j2/src/lib.rs) | Host | 1.91 | default | — |
| astro | [orbital_trajectory](../crates/orbital_trajectory/src/lib.rs) | Host | 1.91 | default | orientation, j2 |
| bench | observation | Harness member | 1.91 | default | attitude/control, attitude/wheel_plant, estimation/navigation, foundation/estimate_tag, resources/shadow_observation |
| attitude | control_target | Harness | — | target | control (build and runtime) |
| attitude | dynamics | Mix | 1.91 | thin | control, astro/trajectory |
| astro | earth_orientation | Mix | 1.86 | thin | orientation |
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
  The Rustler library builds in the caller's tree or local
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
An orientation or J2 edit follows trajectory to dynamics, coverage, platform
and illumination, as well as the direct Astro callers. A trajectory_nif
edit reaches platform and illumination without selecting Cargo. Both root
Cargo files conservatively select the full consumer set.
The Cargo unit runs [workspace tests and both path consumers](../tools/test_rust).
This includes the orientation, J2 and disk tests previously outside the
workspace. Edits to either external example also select that unit.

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
between excluded callers and into members. Each cross-package path must satisfy
both the registry and Mix reachability. Declare each dependency kind separately, including
both target edges to control. Reject cycles and stale entries. Members may
depend only on other members via reviewed unconditional paths without features.
The controller uses the wheel plant only as a development dependency. A change
to a normal dependency requires separate review. Registry, Git, Rustler,
optional, target-specific and build dependencies are excluded from members.

The [member inventory](../crates/members) contains one whitespace-separated
row per member in the order `class owner rust-min directory`. TestPlan
compiles it into the owner map. The audit checks names, minima and membership
against Cargo metadata and checks the [Thumb helper](../tools/check_portable_targets)
selection against the classified libraries. Run it with `--list` to inspect
the selection. Inventory and helper edits select Cargo and the audit.

| Class | Allowed member dependencies, including tests | Library checks |
| --- | --- | --- |
| portable | portable | Host and Thumb, unconditional `#![no_std]` |
| host | portable or host | Host only, std allowed |
| harness | portable | Host and Thumb, unconditional `#![no_std]` |

No crate may depend on a harness. The observation recorder and other host
binaries and tests may use std. Build scripts and procedural macros stay
outside the workspace. Pinned CI compiles each promised library for
`thumbv7em-none-eabihf`. The ordinary host gate requires no target install.

Host calculations preserve the ground operation order, separate sine and
cosine, `powf` and inverse trig calls. [Rust floating-point math](https://doc.rust-lang.org/std/primitive.f64.html)
specifies correctly rounded square root but leaves transcendental precision
unspecified. Verify exact agreement with BEAM on matching builds and math
libraries. Use declared tolerances across profiles and require identical
discrete outcomes. Host tests provide no embedded evidence.

To admit a reusable member, create `crates/<Cargo package name>/Cargo.toml`
and `src/lib.rs`. Prefix new names with the registered Mix owner and an underscore.
Only the three exact host names above predate this convention and belong
to `orbital_astro`.
List the member explicitly in the root manifest and document its path edges and
layer review. Keep Rustler, hardware, clocks, mutable global state, scheduling and
worker pools outside. Require locked offline host builds and tests at its declared
minimum, the pinned lint and documentation checks, and compatible root profiles.
State the numerical profile, review implementations of non-basic math functions
and demonstrate the promised [reproducibility](feature_set/shared_rust_and_flight.md#numerical-identity).
Update members, exclusions, the root lock, this table, the member inventory,
reviewed paths, entry points and external inputs, and selection
tests together. Remove the member's obsolete lock. Recheck all independent
consumer locks, exact fixtures, build costs and clean isolation.

### Remaining native roots

Keep each binding and experiment in its current build root. Before extraction,
verify data provenance and redistribution rights, the declared toolchain
floor, independent fixtures, build isolation and measured benefit. Dependence
on a third-party crate needs separate approval for workspace admission.

| Owner and root | Candidate consumer and benefit | Decision and condition for revisiting |
| --- | --- | --- |
| astro / earth_orientation, j2_batch, trajectory_nif | Ground callers reuse rotations, coasts and timelines | Retain binary decoding, batching and resource lifetimes locally. Revisit only for shared computations beyond the three libraries. |
| astro / gravity_field | Orbit integrator evaluating harmonic acceleration | Separate extraction after coefficient input and numerical parity checks. |
| attitude / dynamics | Standalone simulator integrating the plant | Separate extraction with fixed state and diagnostics plus replay budgets. |
| sgp4 / sgp4 | Catalog propagator sharing element and epoch handling | Separate extraction preserving compiler identity checks and the existing floor. |
| astro / msis | Drag model reusing density profiles | Defer until the [coefficient table](../packages/orbital_astro/priv/nrlmsise00/README.md) generated into Rust at build time has a reviewed, build-script-free representation. |
| astro / ocean_loading | Site displacement solver reusing epoch sums | Defer until a caller supplies validated constituent tables and site results. |
| conjunction / pc3d | Risk evaluator sharing probability integration | Defer pending review of nalgebra and libm and independent tail cases. |
| contacts / network | Scheduler reusing rate interval merges | Retain until a standalone grid caller demonstrates batch savings. |
| events / crosslink | Pair search reusing sign changes | Retain until a caller verifies boundary attribution and event counts. |
| coverage / coverage | Survey planner reusing dense access scans | Retain until a second caller validates gap statistics and memory costs. |
| reflector / illumination | Power study sharing finite-disk replay | Retain until a caller needs the batch beyond trajectory geometry. |
| mission_analysis / platform | Resource simulator sharing timeline evaluation | Retain until typed inputs reproduce packed timeline results and throughput. |
| link / optical | Link planner sharing channel scans | Defer pending libm review and independent channel cases. |
| radiation / radiation | Exposure study reusing weighted integration | Retain until a caller validates endpoint weights and packed-array costs. |
| bench / observation and variational_rhs, link / wave_optics, attitude / control_target | Research replay, derivatives, FFT trials and target links | Keep private. Preserve rustfft, experiment optimization and linker constraints separately. Revisit only a demonstrated reusable subroutine. |

## Migration evidence and rollback

### Host astronomy libraries

On an Apple M1 Pro with macOS 26.6.2 and Rust 1.100.0, the median of
three serial clean/warm pairs gave these wall times in seconds. Each Cargo
operation started with a fresh output directory. Mix used package-local
`mix clean` with dependencies present, then two compiles with warnings as
errors. Coverage used `cargo clean` followed by two runs of its build script.

| Operation | Before clean / warm | After clean / warm |
| --- | ---: | ---: |
| Workspace tests | 12.452 / 2.471 | 13.038 / 2.582 |
| Clippy | 1.393 / 0.069 | 1.360 / 0.068 |
| Documentation | 0.670 / 0.058 | 0.745 / 0.073 |
| Thumb library check | 0.399 / 0.026 | 0.412 / 0.032 |
| Astro Mix compile | 8.176 / 0.546 | 8.202 / 0.529 |
| Attitude Mix compile | 7.100 / 0.626 | 7.245 / 0.634 |
| Coverage | 3.937 / 0.050 | 3.926 / 0.049 |

Documentation now includes three additional libraries. Warm Thumb selection
adds a shell helper and took 6 ms longer for the same six libraries.
A standalone release caller recorded three binary64 values per iteration
for 500,000 varying inputs per case. All recorded bytes matched. Median
nanoseconds per call including storage across seven runs after warmup were
42.28 to 42.18 for Earth rotation and celestial axes, 84.96 to 84.01 for
J2 position and 97.98 to 91.41 for disk visibility. These local samples
establish no speedup. The adapter interfaces and data movement did not change.

All six dynamic libraries changed hashes with the new crate paths.
Sorted demangled text symbols matched. Earth orientation gained 64 bytes
in the spans containing NIF initialization and error formatting. Other
text sizes matched. A temporary orientation edit triggered reinstallation.
Restoring the source and rebuilding in the same Mix root reproduced the
original post-move bytes. Cleaning Astro preserved standalone, attitude
and optional outputs.

For rollback, revert the host move, checks, inventory and guidance together.
Restore all three package-local locks and adapter paths, rebuild all seven
callers and repeat the affected tests and target checks on matching workers.

### Earlier portable migration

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
