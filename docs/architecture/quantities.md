# Neurri design study

**Recommendation for review.** Give public inputs and outputs small types
that express their engineering meaning. Accept explicit unit conversions
when data enters a model. Preserve the exact representation of values
already in the model's units. Keep general dimensional algebra behind
adapters until a second consumer needs it.

For instance, one decimal MB of new imagery and three decimal MB of offered
service have identical dimensions. Reversing them changed planned delivery
from three MB to one in the overfull recorder experiment. A unit library
alone cannot tell which value came from the contact.

```rust
let step = Change {
    produced: ProducedMb::from_bits(8_000_000.)?,
    offered: OfferedMb::from_mb(3.)?,
    delta: DeltaWh::from_wh(-1.)?,
};
```

This [experimental caller](experiments/quantities/main.rs) uses ordinary
double precision. Consumption minus generation can be negative. Production
and offer must be finite and nonnegative. Planned service grants no
confirmation. The [domain types](experiments/quantities/lib.rs) keep their
fields private. Only the adapter needs to know which double occupies which
slot. Avoid making its positional array constructor part of a public SDK.

## Ownership and alternatives

The [ground unit policy](../../packages/orbital_foundation/lib/orbital/foundation/units.ex)
defines suffixes, kilometres and 8,000,000 bits per decimal MB. A
[component fact](../../packages/orbital_components/lib/orbital/components/fact.ex)
also carries printed units, ranges and tolerance evidence. Retain that
information when extracting a model input. A floating-point quantity
alone cannot reproduce the source fact.

- **Model owners** define accepted units, valid ranges and distinctions
  like absolute temperature versus a difference, or production versus
  offer. Keep role types beside their model until a second owner needs
  the same contract. Avoid global implicit conversions and public backend
  type parameters.
- **Scientific foundations** can share conversions and dimensional algebra.
  [uom](https://docs.rs/uom/0.38.0/uom/) is a candidate for portable SI
  operations. [quantity](https://github.com/itt-ustutt/quantity/blob/ab7491012901a585ba03608fd81b79425015632b/src/ad.rs)
  is worth retaining as a host reference for unit-aware differentiation.
  The cost of narrow types is maintaining each valid operation ourselves.
  Prefer an evaluated library internally when that cost becomes material.
- **Adapters** check untyped input once at each trust boundary in the
  original order. Decode canonical values without normalization. Explicit
  conversions must check the result for overflow and preserve provenance.
  A production API still needs a rounding and underflow policy for extreme
  conversions and exact integer counts. These fixtures use binary64.
- **OTP** retains eligibility, sorting, scheduler choice, evidence rendering,
  distributed recovery and public reports. Preserve the [existing handoff](boundaries.md#projecting-resources)
  and unknown state. A switch would require independent verification of the
  candidate through those paths and an explicit dependency policy review.

## Which mistakes compile?

The [compiler probes](experiments/quantities/probes.sh) compile a valid call
before changing one argument. Each compiler accepted all 16 controls. Of
16 substitutions, 13 failed with a type mismatch and three compiled.
A dependency or import failure cannot satisfy a negative test.

| Substitution | Narrow types | uom | quantity |
| --- | --- | --- | --- |
| Offered service for production | Rejected | Two aliases for Information compiled | Volume roles supplied by the domain |
| Torque for energy | Rejected | Named Torque rejected | Force times length compiled as Energy |
| Temperature interval for absolute temperature | Rejected | TemperatureInterval rejected | A difference of kelvin values compiled as Temperature |
| Frequency for angle | Rejected | Rejected | Rejected |
| Acceleration for a position gradient | Rejected | Checked by dimensional reduction in the positive calculation | Rejected |

Force times distance is legitimate work. A torque represented by the same
product loses the moment interpretation. Require a named moment at the
boundary. The probes test these specific representations. They do not
establish that other encodings are impossible. The temperature and angle
wrappers here test type identity only.

## Gravity and charging

The [physics checks](experiments/quantities/physics.rs) use the [shared force law](experiments/gravity.rs).
Inputs in metres and kilometres returned the same nominal acceleration at
[6000, 3000, 2000] km with μ = 398600.4418 km³/s². The origin was refused.
For the x component, the independent derivative is
μ/r³ × (3x²/r² − 1) = 1.399263763087 × 10⁻⁶ s⁻². All three checks agreed
within 10⁻¹³ relative.

A one-metre perturbation seeds 0.001 km. Multiply the resulting derivative
in (km/s²)/m by 1000 to express it in s⁻². The narrow wrapper applies the
scale explicitly. uom checks the quotient of acceleration and length
against squared frequency. With quantity the independent variable is a
length in metres and the force result is an acceleration in m/s².
Differentiation infers the inverse-square-time output type. The
[arithmetic study](experiments/comparison/README.md) checks additional
directions and second derivatives. These are local partials at fixed
epoch and frame.

For a battery starting at 90 Wh with a 100 Wh limit, charging for one hour
at 9, 10 and 11 W yielded 99, 100 and 100 Wh. The slope with respect to
power has dimensions of time. The unclipped slope is 3600 seconds, or
1 Wh/W. At the limit the two-sided slope is undefined. Above it the
slope is zero. Only the smooth branch was differentiated. This charge
example uses a positive input for generation, opposite to the projection's
signed change in energy **used**.

## Replay is stricter than physical equivalence

The [ground comparison](experiments/quantities/ground.exs) independently
packs the same three native doubles as [Ordered.project](../../packages/orbital_resources/lib/orbital/resources/resource_projection/ordered.ex).
It compares the typed Rust input, all 13 output columns and the overflow
total byte for byte against the [binding](../../packages/orbital_resources/native/resources/src/projection.rs).
Both use the [portable projection](../../crates/orbital_resources_projection/src/lib.rs).
This isolates conversion and ordering. Independent arithmetic and report
checks remain necessary.

- Empty, single, 256 and 257 row inputs matched on both toolchains, starting
  with 103 MB in a 100 MB recorder. Empty history reported 3 MB excess.
  The normal binding accepted 256 rows and rejected 257. The dirty binding
  accepted both. OTP handles an empty history locally.
- On a valid row followed by an arithmetic overflow and then negative
  production, both entry points returned the first 104 bytes and failure
  index one. Scanning the whole batch for negatives first would change
  that outcome. A negative amount encountered first is a bad argument.
  The caller renders the successful prefix before raising arithmetic failure.
- The [binding tests](../../packages/orbital_resources/test/projection_binding_test.exs)
  check truncated input and nonfinite values. The [report baseline](../../packages/orbital_resources/test/projection_baseline_test.exs)
  checks malformed nested evidence, summary order, signed zeros and frozen
  artifact digests. The [worker checks](../../packages/orbital_resources/test/projection_workers_test.exs)
  exercise the unchanged ground path with reordered work and retry.

In the 257-row fixture both libraries changed **52 energy fields** when
converting Wh through joules and back. uom also changed 15 offered volumes
through its information base unit. At 256 rows the counts were 51 and 15.
The quantity path kept the domain's decimal MB values. Both conversions
turned a finite 10³⁰⁶ Wh stress input accepted by the projection into
infinity. Checked canonical packing preserved every field, including
signed zero. These are input differences on one fixture, with no estimate
of their frequency in real missions.

## Cost and target evidence

Median microseconds per batch on Apple Silicon, release builds. Each cell
gives Rust 1.91 followed by 1.100. The [driver](experiments/quantities/main.rs)
takes nine samples of 2,000 batches. Packing uses caller-owned storage.
Projection includes packing, decoding and consuming each result in Rust.

| Operation | 256 rows | 257 rows |
| --- | ---: | ---: |
| Direct pack | 0.285 / 0.196 | 0.087 / 0.074 |
| Pack previously checked types | 0.105 / 0.109 | 0.085 / 0.083 |
| Validate and pack canonical values | 0.997 / 1.451 | 0.489 / 0.565 |
| Validate and normalize MB and Wh with uom | 1.593 / 1.348 | 0.910 / 0.892 |
| Validate and normalize Wh with quantity | 0.677 / 0.804 | 0.513 / 0.577 |
| Direct pack and projection | 5.313 / 4.845 | 5.295 / 4.835 |
| Checked pack and checked decode with projection | 5.809 / 5.507 | 5.883 / 5.594 |

The first packing samples varied substantially. Use these for scale only.
The typed and raw rows each occupied 24 bytes. Each library's energy value
occupied eight bytes. The counted Rust loops allocated zero times on the
host. Prechecking a whole extra array would require another 6,168 bytes
for 257 rows and could change error order. Prefer streaming per-row checks.

Separately, the existing ground pack took about 9–10 µs and the complete
ordered call took 82–83 µs at 256 rows and 95–97 µs at 257, across two
runs with nine samples of 200 calls. These include neither public report
preparation nor distributed execution. The NIF allocates its output.
Ground timings use the same installed binding in both runs.

The [locked experiment](experiments/quantities/quantities.lock) uses
[uom 0.38.0](https://github.com/iliekturtles/uom/blob/5cef189125fa8da7ee7f910b056eaeda13726eab/Cargo.toml)
(Rust minimum 1.68) and [quantity 0.16.0](https://github.com/itt-ustutt/quantity/blob/ab7491012901a585ba03608fd81b79425015632b/Cargo.toml)
(minimum 1.89), both MIT or Apache-2.0. The host differentiation feature
adds num-dual and nalgebra. Rust 1.100 type-checked the portable adapter
and projection on Thumb with no third-party units and with only the
`si` and `f64` features of uom. Even without differentiation, quantity's
dependency on num-traits required `std` there. Linking, stack limits,
device execution and complete transitive licensing remain unverified.

## Reproduce

From the repository root with Rust 1.91.0 and 1.100.0 and the
`thumbv7em-none-eabihf` target installed for 1.100.0, run the
[isolated script](experiments/quantities/run.sh). Only the first invocation
needs network access for an empty registry cache.

```sh
sh docs/architecture/experiments/quantities/run.sh --fetch
sh docs/architecture/experiments/quantities/run.sh
```

To compare against the local binding, build the test profile and run
the ground checks as well.

```sh
tools/test --only-changed --jobs 1 orbital_resources -- --include integration \
  test/projection_baseline_test.exs test/projection_binding_test.exs \
  test/projection_service_test.exs test/projection_workers_test.exs
sh docs/architecture/experiments/quantities/run.sh --ground
```

All experimental builds use a temporary Cargo project. The negative Thumb
check requires the specific missing standard library diagnostic. Reassess
the candidate if it starts compiling. Removing the experiment leaves the
workspace, bindings, reports and checkpoints unchanged. Review the typed
orbit caller with time and frame constraints before selecting any shared
public quantity library.
