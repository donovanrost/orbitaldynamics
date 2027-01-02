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
