# A shared point-mass expression

Can ordinary acceleration and local sensitivity use one expression without
requiring a public scalar trait? [The standalone Rust test](gravity.rs)
uses a concrete double-precision call and a private generic expression.
It also evaluates the expression with single precision and a directional
jet containing a value and its first two derivatives.

Run from the repository root on a host with the two Rust toolchains.

```sh
out=$(mktemp -d)
for version in 1.91.0 1.100.0; do
  rustup run "$version" rustc --edition 2024 -Dwarnings -O --test \
    docs/architecture/experiments/gravity.rs -o "$out/gravity" || exit 1
  "$out/gravity" --nocapture || exit 1
done
```

## Independent checks

For position **r** in km, radius R in km and constant μ in km³/s², the
acceleration is −μ **r** / R³. Seed one position coordinate at a time.
For output component i and input coordinate j, the independent first
derivative is μ (3 rᵢ rⱼ / R⁵ − δᵢⱼ / R³), with δᵢⱼ equal to one for
matching indices and zero otherwise. Differentiating again in that same
direction gives 3 μ ((2 δᵢⱼ rⱼ + rᵢ) / R⁵ − 5 rᵢ rⱼ² / R⁷).
The test uses a separate norm calculation for these references.

Both optimized runs on Apple Silicon passed three tests. Across two
off-axis positions with μ = 398600.4418, the table rounds the maximum observed errors upward.

| Comparison | Observed | Test limit |
| --- | ---: | ---: |
| Single precision against double precision formula, relative | 2.19 × 10⁻⁷ | 10⁻⁶ |
| Full position Jacobian, absolute in s⁻² | 6.36 × 10⁻²² | 10⁻¹⁹ |
| Second coordinate derivatives, absolute in km⁻¹ s⁻² | 5.17 × 10⁻²⁵ | 10⁻²¹ |

For a third position, scaling the radius vector by 1 + t scales acceleration
by (1 + t)⁻² near zero. The derivatives with respect to this dimensionless
t at zero must equal −2 and 6 times the initial acceleration. The tests
also reject the origin, nonfinite inputs, nonpositive μ and extreme values
that overflow or underflow the intermediate scale.

## Interpretation

This demonstrates reuse inside one smooth, fixed-frame host calculation.
The limits are regression tolerances for these examples. They establish
neither global error bounds nor equality to the production J2 operation
order. The test uses named boundary types and a small private arithmetic
trait. It assumes consistent units and does not establish dimensional
algebra, mixed partials, interval containment, arbitrary precision, solver
sensitivities, embedded execution or the complete public orbit API.
In particular, requiring every backend to implement `Copy` would prematurely
restrict the [candidate choices](../numerics.md).

## Independent checks before comparing backends

Use the following record for each scientific comparison. Keep results tied
to a revision. On a failed control, withhold the comparison and restore the
previous experiment and its inputs as a unit. No production dispatch depends
on this harness.

| Evidence | Required information |
| --- | --- |
| Claim and domain | Specify the operation, independent variables, units, frame, epoch, valid range, branch and failure status. |
| Build and input identity | Record revision, target, compiler, flags, feature and dependency selections, fixture digest, model parameters and event identities. |
| Reference and acceptance | Give a separate derivation or independent implementation. Freeze the norm, absolute or relative threshold and behavior at zero before measuring. |
| Negative control | Alter one input, decision or output. Identify the check that must fail. A comparison that admits the altered case is inconclusive. |
| Result and limits | Report residuals, exact decisions, unsupported cases, costs and rollback. Separate arithmetic checks from target, scheduling and physical validation. |

An analytic reference can establish pointwise accuracy. Bitwise equality
for an identical build and operation order is a separate replay test.
Derivatives need their own reference with fixed independent variables.
An interval needs an inclusion argument and justified rounding at every
operation. Agreement at selected points alone cannot establish containment.
Distributed evidence additionally needs matching worker builds, ordered
inputs, an interrupted run, selected retry and the accepted debit history.

### Fault injection

Run the [comparison harness](evidence.rs) from the repository root.

```sh
sh docs/architecture/experiments/check-evidence.sh 1.91.0
sh docs/architecture/experiments/check-evidence.sh 1.100.0
```

The [driver](check-evidence.sh) prints compiler details and SHA-256 input
identities. It builds the actual portable recorder and resource projection
directly with optimized rustc. Both Apple Silicon runs passed all six tests,
including the three gravity checks above.

| Case | Expected evidence | Deliberate corruption detected |
| --- | --- | --- |
| Force derivative | At [6000, 3000, 2000] km the radius is exactly 7000 km. Evaluate the first Jacobian column independently with the unit radial vector. | Reversing the sign of the off-diagonal y component exceeds 10⁻¹⁹ s⁻². |
| Unit conversion | Convert the same position from metres to km and compare to an inverse-square magnitude times the unit direction. | Omitting the conversion scales acceleration by a factor of 10⁻⁶. |
| [Shortened contact](../../../examples/contested_schedule_consumer/src/calendar.txt) | One planned offer of 15 MB against 250 MB leaves 235 MB. Match build label, case, ordered events and binary64 balances exactly. | Repeating the step leaves 220 MB and 30 MB of offers. Conservation still holds. Both duplicate service and a substituted build label fail the receipt comparison. |

The nonzero acceleration components get a relative tolerance of 10⁻¹⁴
to allow rounding in a short binary64 expression with a different evaluation
order. The gradient scale μ/R³ is about 10⁻⁶ s⁻² here. An absolute 10⁻¹⁹
s⁻² allows cancellation near zero without accepting a sign error at this
point. These local budgets do not transfer to near-singular positions.
The small integer fixture needs no rounding tolerance.

The receipt is a local test of comparison policy. The projection processes
every supplied row. Deduplication belongs to the caller. The experiment
neither authenticates a worker nor exercises distributed recovery.
