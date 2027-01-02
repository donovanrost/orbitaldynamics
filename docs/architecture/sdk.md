# A typed orbit entry point for Ortzi

See [Orbita](../rust.md#dated-point-mass-orbits) for the implemented host API.
It keeps result construction inside the solver call. The original study follows.

**Recommendation for review.** Offer a small, optional host entry point
for the common orbit calculation. Put the checked data and force evaluation
in the underlying libraries. Re-export their types so a caller can move
between the short call and the solver without converting a state or changing
its provenance. Keep the solver available directly for custom forces,
settings, stops and history.

The [experiment](experiments/sdk/run.sh) stages three separate Cargo callers
outside the workspace. Names here are local to the experiment. No package,
binding or scientific default has been released.

## A first orbit

An engineer with a resolved epoch and fresh Earth-centred GCRF coordinates
can use the [short import](experiments/sdk/simple.rs) and the shared
[example](experiments/sdk/example.rs). This circular fixture starts 1 fs
past an integer second. The integer seconds count from 2000-01-01 noon TAI.
The caller supplies the Earth origin instance, context revision and
gravitational parameter explicitly.

```rust
use orbit_sdk::*;

fn coast() -> Result<Orbit, Error> {
    let epoch = Tai::new(536_500_800, 1)?;
    let mu = MuKm3PerS2(398_600.441_8);
    let context = Context::new(Earth(399), 17, epoch, mu)?;
    let s = (mu.0 / 35_000.).sqrt();
    let state = State(
        PointKm(V([6000., 3000., 2000.])),
        VelocityKmPerS(V([-s, 2. * s, 0.])),
    );
    propagate(context.orbit(state)?, Span::seconds(600))
}
```

Use `end.sample()` on the returned orbit for the state, frame, exact epoch
and revision. Request `end.partials()?` for the acceleration, the full
position Jacobian in s⁻² and a radial second derivative at **that same
sample**. Both calls use the gravitational parameter bound at construction.
The latter evaluates the local force, so it cannot supply a state transition
matrix through 600 seconds of integration.

- **Fresh coordinates.** `context.orbit(state)` declares their meaning.
  The caller is responsible for the source units and axes. The library
  checks finite components and whether the force is defined.
- **Existing data.** Use `context.bind(row)` with the original stamp and
  frame. A matching label rounded to seconds is insufficient. An origin
  instance, epoch or revision mismatch is a distinct error. The small
  example trusts the provider's revision identifier. A production context
  needs an immutable mapping to the model, parameters and source publications.
- **Time.** Add a nonnegative span in checked integer femtoseconds.
  The [trajectory clock](../../crates/orbital_trajectory/src/ephemeris.rs)
  differences split labels before projecting relative to the start.
  An exact 600 s succeeds and retains the original 1 fs. A span of
  600 s plus 1 fs cannot round-trip through this solver's seconds and
  returns `Error::Precision`. Stage time is elapsed from the start. This
  point mass is autonomous. A time-varying source must also specify how
  stage times map to its own clock.
- **Numerics.** The [short call](experiments/sdk/sdk.rs) uses the host
  DOP853 cursor with binary64, no stops or retained steps and
  [default settings](../../crates/orbital_astro_numerical/src/solver.rs).
  Absolute position and velocity tolerances are 10⁻⁶ km and 10⁻⁹ km/s,
  relative tolerance 10⁻¹², step limits 10⁻⁶ to 300 s, automatic first
  step and a million-step limit. These are solver settings. Global error
  still needs an independent check.

## A custom force and the cost of direct access

The [direct caller](experiments/sdk/direct.rs) imports the frame, model
and solver packages. It asks the orbit for a checked plan, passes the raw
Cartesian state, force, elapsed zero, duration, settings and stops to
`Cursor::new`, samples the cursor and calls `plan.finish`. It translates
both solver errors without losing the cause. This is the exact setup the
short call takes over. Both callers use the same `Orbit::partials`.

The [custom force test](experiments/sdk/custom.rs) implements `Dynamics`
for a constant acceleration in km/s². Use the plan's relative seconds
and the initial Cartesian state, substitute the force in the cursor,
then compare the result against r₀ + v₀t + at²/2 and v₀ + at. The
test keeps that result separate from the point-mass orbit. An external
force owns its own error and derivative contract. Keep trial calls free of
committed effects because an adaptive solver may retry a stage.

The direct caller can supply a different sample to `finish`. It validates
the components and attaches the planned metadata but cannot prove which
cursor or force produced the arrays. Before production use, pair a typed
result with its producing run and model revision inside the solver adapter.
Avoid exposing a public operation that can certify arbitrary arrays. The
short path already controls the complete call.

## Dependency direction

Arrows point from a consumer to a dependency. Each line describes a
proposed boundary. Only the orbit slice is exercised here.

```text
Phoenix → public Elixir APIs → OTP workflow → Elixir adapter → package NIF
Python application → wheel extension ─┐
CLI application → command adapter ───┼→ optional host orbit SDK
package NIF → Rust adapter ──────────┘
optional host orbit SDK → checked orbit model, host solver, frame types
direct Rust application → checked orbit model, host solver, frame types
checked orbit model → host solver interface, trajectory clock, frame types
host solver → trajectory, gravity
trajectory → orientation, gravity
portable frame types → portable rotation
portable flight application → selected portable models → portable foundations
```

The staged [model](experiments/sdk/model.rs) implements the host solver's
existing trait. The solver has no dependency on that model or the SDK.
Keep reusable portable laws below any host trait implementation. This
prototype links the smooth expression into a host library. Only the frame
and rotation branch was checked for Thumb here.

| Caller | Direct package dependencies | Distinct transitive closure excluding caller |
| --- | ---: | ---: |
| [Existing Gravity and Cursor](experiments/sdk/baseline.rs) | 1 | 4 |
| Typed direct | 3 | 7 |
| Typed SDK | 1 | 8 |

The baseline reaches numerical integration, trajectory, orientation and
J2. The direct route adds the study model, frame types and foundation
rotation. The SDK adds itself. There are no registry or Git dependencies,
language runtimes or native binding packages in the staged graph. The
downstream `partials` switch changes which operation the executable calls.
Consumers can always request derivatives without enabling a library feature.

## What the tests distinguished

The [compiler probes](experiments/sdk/probes.sh) made three valid calls and
four invalid ones per typed caller per compiler. Both accepted a point and
velocity, a fixed-to-inertial transform on a fixed state and binding an
inertial row. Both reported E0308 for velocity in the point slot, a
displacement in the point slot, the reversed static path and binding a
fixed row as inertial. The raw solver's two arrays share one type.

The [runtime checks](experiments/sdk/checks.rs) cover dynamic origin,
a one-femtosecond mismatch, revision, negative duration, overflow,
precision loss, invalid split labels, nonpositive μ, nonfinite state,
zero radius and underflow in the radius calculation. Zero duration keeps
the original state and stamp. A synthetic rotating station at rest in
fixed coordinates acquires inertial velocity. The independent centred
difference of its positions at ±0.5 s agrees within 2 × 10⁻¹⁰ km/s.
See the [frame study](frames.md) for the moving station and ground checks.

For the circular orbit with radius 7000 km, use n = √(μ/r³) and compare
each component with the analytic rotation of the initial position and
velocity over 600 s. Both typed routes returned the same printed values on
both compilers, also with derivatives enabled. The terminal position was
approximately (2901.521372, 6167.160703, 1596.027126) km. Against the
analytic solution, maximum component errors were 1.916 × 10⁻⁸ km and
1.195 × 10⁻¹⁰ km/s or less for all three callers. The budgets for this
fixture are 10⁻⁶ km and 10⁻⁹ km/s.

The [smooth expression](experiments/gravity.rs) multiplies by a negative
reciprocal radius three times. Production [gravity](../../crates/orbital_j2/src/lib.rs)
uses a power in its existing replay order. Terminal x was
2901.5213716436197 km in the study and 2901.521371643621 km in production.
This difference matters for exact replay. Preserve the production operation
order and evidence until an explicit migration decision.

The specialist path evaluates four binary64 directional jets with the same
smooth expression. Compare acceleration against −μr/|r|³, each Jacobian
entry against μ(3rᵢrⱼ/|r|⁵ − δᵢⱼ/|r|³), and the second derivative along
(1 + u)r against six times the acceleration at u = 0. Absolute component
budgets are 2 × 10⁻¹⁴ μ/|r|², 3 × 10⁻¹⁴ μ/|r|³ and 2 × 10⁻¹³ μ/|r|²
respectively. Cases include both endpoints and (0.0001, −0.0002, 0.0003)
km, an arithmetic stress case. An independent SI calculation checks the
factor of 1000 on acceleration and radial curvature. The factors cancel
in the Jacobian when both input and output lengths change.

These partials describe a smooth region. There is no derivative contract
across a force switch, clipping, an event, a rejected step or a singularity.
See the [arithmetic study](experiments/comparison/README.md) for other
backends and bounds. No higher precision or interval solver was tested here.

## Host cost

One release run on aarch64-apple-darwin. Entries give median microseconds
per complete arc with the range of nine batches, then Mach-O `__text`
bytes. The [harness](experiments/sdk/harness.rs) warms up 32 times and
times 2048 calls per batch. Each includes input construction and a fresh
cursor. The partials rows also compute the terminal field. Sizes include
the harness and output formatting. Allocation counting covers one complete
call before printing and found zero global allocator calls in every case.

| Path | Rust 1.91.0, µs | Text bytes | Rust 1.100.0, µs | Text bytes |
| --- | ---: | ---: | ---: | ---: |
| Production baseline | 6.89 (6.79–12.47) | 255392 | 6.15 (6.01–16.57) | 253096 |
| Direct | 4.83 (3.88–11.01) | 257712 | 4.98 (3.52–7.68) | 254120 |
| SDK | 5.35 (3.69–13.01) | 257988 | 4.70 (3.49–9.80) | 253544 |
| Direct with partials | 5.05 (3.73–9.44) | 263292 | 4.86 (3.55–10.29) | 258984 |
| SDK with partials | 4.81 (3.74–12.30) | 263300 | 5.26 (3.57–9.39) | 258152 |

The routine SDK and direct callers differ by less than 600 text bytes on
each compiler. Timing ranges overlap and the ordering changes. Choose the
entry point for the setup it removes. The baseline uses different force
arithmetic, so these timings cannot isolate the cost of type checking.

## Binding proposal

Use one versioned request and response contract. The following example
shows exact integer strings for transport through JSON. Native callers
can keep checked integers. A named context must resolve to the same Earth
instance, axes, parameter, time convention and model revision on every
worker. Reject conflicting declarations before starting a solver.

```json
{
  "schema": "orbit/v1",
  "operation": "propagate",
  "context": "17",
  "origin": {"family": "Earth", "instance": 399},
  "axes": "GCRF",
  "epoch": {"scale": "TAI", "origin": "2000-01-01T12:00:00", "sec": "536500800", "fs": "1"},
  "duration_fs": "600000000000000000",
  "position_km": [6000, 3000, 2000],
  "velocity_km_s": [-3, 6, 0],
  "model": {"law": "point_mass", "mu_km3_s2": 398600.4418},
  "terminal_partials": true
}
```

This example uses the SI conversion test's velocity. Validate schema,
units, vector lengths, finite components, integer ranges, scale and
revision. Reject unknown conventions. Pass the decoded row through
`bind`. Return the same metadata with the terminal epoch
(536501400, 1), state and requested field, including Jacobian row and
column order (acceleration component, position component). Carry model
and solver versions with persisted results. A failed projection returns
a stable code such as `precision`, field `duration_fs` and the original
value. Distinguish a bad request, incompatible context, force domain and
solver failure, retaining nested causes. Publish no partial success.

| Surface | Ownership and distribution | Failure behavior |
| --- | --- | --- |
| Python | A platform wheel wraps the Rust host API. Validate and copy small vectors into owned Rust values. Release the interpreter lock around long work. Return owned arrays with metadata. | A typed exception carries the stable code, field, request context and cause. |
| CLI | A standalone binary reads a versioned request and writes a single result on stdout. Pin the binary and data revision in batch manifests. | Write the structured diagnostic to stderr. Reserve exit 2 for invalid inputs and 3 for execution failures. |
| Elixir | Mix builds the package-local Rustler adapter as needed. Validate exact integer parts before narrowing. Copy inputs into owned values for bounded native work. OTP distributes requests and owns checkpoints, retries, deduplication and approval. Reconstruct node-local resources from durable revisions. | Translate into the existing public result contract at the package boundary. Keep structured causes internally. Do not retry permanent data errors as worker loss. |

These are adapter designs. No binding, wire parser, distributed replay
or ground API changed. Before adoption, test the same valid and malformed
requests through each binding, pin format and release compatibility, and
replay existing ground workflows with worker loss.

## Reproduce

From the repository root with rustup, both host toolchains, the Rust 1.100.0
Thumb target and a host linker installed, run

```sh
sh docs/architecture/experiments/sdk/run.sh --lint
```

Omit `--lint` if Clippy is unavailable. The script creates a temporary
workspace, generates a path-only lock offline, rejects external sources,
runs release tests and compiler probes, lists the dependency closures,
compares printed states and fields, and checks the frame library for
`thumbv7em-none-eabihf`. On macOS it uses `otool` for text size.
The Rust example needs no Elixir or Erlang installation. The temporary
workspace is discarded on exit. Removing this study and its guide link
leaves production behavior and workspace membership unchanged.
