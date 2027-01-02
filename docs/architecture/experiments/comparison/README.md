# Comparing arithmetic for one force law

**Recommendation for review.** Keep a typed double-precision default.
Offer local sensitivities as a separate operation with explicit independent
variables and output units. Use the same smooth physical expression.
Treat validated bounds and discrete decisions as distinct requests.
Keep the choice of differentiation library private.

## Reproduce on a host

This experiment runs outside the Cargo workspace. It needs Python 3,
rustup and the Rust 1.91 and 1.100 toolchains. Run from the repository root.

```sh
# Only the first command needs network access on an empty registry cache.
sh docs/architecture/experiments/comparison/run.sh --fetch
sh docs/architecture/experiments/comparison/run.sh
```

The [driver](run.sh) stages the [manifest](manifest.toml), [locked graph](comparison.lock)
and the same [gravity expression](../gravity.rs) in a temporary directory.
It builds both versions offline, checks the [Rust results](main.rs) with an
[independent reference](reference.py) and removes the temporary files. On
Apple Silicon it also prints optimized symbol boundaries and stack adjustments.

## Pointwise results

We compared a hand-written directional jet and the
[second-order dual type](https://github.com/itt-ustutt/num-dual/blob/e3e7eb78fb99c2e63b8b1cc9b081de21422c06ca/src/datatypes/dual2.rs)
with the analytic inverse-square law. Both compute a value, a first derivative
and a second derivative for one input direction per call. Three coordinate
seeds give the full Jacobian and the diagonal of each component's Hessian.
Mixed second partials were outside this comparison.

The Python reference uses the exact binary64 inputs and closed-form
derivatives expressed in terms of the unit radial vector. It evaluates
each reference at 50 and 90 decimal digits. The results must agree within
10⁻⁴⁶ relative. This checks stability of the reference, not a proof of
correct rounding. The fixture uses μ = 398600.4418 km³/s². Seed magnitudes
1 and 0.001 represent perturbations measured in kilometres and metres,
respectively, with output in km/s² throughout. The first derivative per
metre is 1/1000 of that per kilometre and the second is 1/1000000.

| Position in km | Largest relative error, local jet | Largest relative error, num-dual |
| --- | ---: | ---: |
| [6000, 3000, 2000] | 2.39 × 10⁻¹⁵ | 1.54 × 10⁻¹⁵ |
| [0.006, 0.003, 0.002] | 1.78 × 10⁻¹⁵ | 2.51 × 10⁻¹⁵ |

These rounded-up maxima cover all 72 rows of values and derivatives. Both
toolchains passed the [previous regression budgets](../README.md) on the
orbital fixture, scaled for input units. At the second position, a numerical
stress case far outside the physical domain of an Earth orbit, the radius is
a million times smaller. For a point mass, acceleration grows by 10¹²,
the position gradient by 10¹⁸ and the second derivatives by 10²⁴. The check
uses 10⁻¹² relative on the nonzero results there. The origin is refused.
Production validity bounds must come from the selected physical model.

## Enclosures and discontinuities

The [interval implementation](interval.rs) covers finite closed intervals
on these fixtures only. Assume binary64 round-to-nearest, gradual underflow
and separate operations, including correctly rounded
[square root](https://doc.rust-lang.org/std/primitive.f64.html#method.sqrt).
Start with exactly representable integer box endpoints and the supplied
binary64 value of μ. Widen lower and upper results of every elementary
operation to their adjacent representable values in the outward direction.
The widening absorbs rounding to nearest under these assumptions.

Addition is monotone. The extrema of a product over a rectangle occur at
corners, so enclose all four endpoint products. Repeated occurrences of a
variable can widen the answer but preserve containment. On a strictly
positive squared-radius interval both square root and negative reciprocal
are increasing. Widen them separately. Refuse the evaluation if the lower
radius bound cannot be separated from zero. The implementation stops on
overflow. It does not support arbitrary unbounded intervals or certify a
different rounding environment.

For ±1 km around the first position the x acceleration fell inside
[−0.006978464, −0.006966747] km/s², rounded outward for display.
All three computed component bounds included the 27 combinations of
endpoints and midpoints evaluated at 90 digits. These samples test the
implementation. The inclusion argument above establishes containment for
the whole box under the stated assumptions. The cube [−1, 1]³ was refused.

A lossless battery starts with 90 Wh and stores at most 100 Wh. With a
constant input for one hour its final charge is min(100, 90 + P) Wh for
P in watts. The tested slopes at 9 and 11 W are 1 and 0 Wh/W. At 10 W
the charge is well-defined but the two-sided derivative is undefined.
The branch test uses the supplied power so rounding the sum cannot decide
which slope to report. The two interval endpoints can be capped separately
because this function is monotone. The outward result for [9, 11] W
was [98.99999999999999, 100] Wh.

These results answer different uncertainty questions. With equally likely
9, 10 and 11 W inputs, exhaustive enumeration gives charges 99, 100 and
100 Wh, mean 299/3 Wh and variance 2/9 Wh². Linear covariance propagation
through a single slope at 10 W has no valid derivative. Sampling estimates
statistics under a chosen distribution and can miss extrema. The enclosure
bounds all input powers in the stated interval without assigning probabilities.

## Host costs and target limits

One release run on an Apple M1 Pro, Rust 1.100.0, with warmup and nine
batches of 200,000 calls per row. The single-threaded driver uses opaque
inputs and outputs. Durations include the call and its result. A derivative
call returns one column. The interval call evaluates one box.

| Operation | Median ns/call (range) | Result bytes | Code bytes | Success-path frame bytes |
| --- | ---: | ---: | ---: | ---: |
| Ordinary f64 | 7.46 (7.44–39.55) | 24 | 256 | 0 |
| Local jet | 43.91 (35.91–72.22) | 72 | 932 | 208 |
| num-dual | 32.96 (32.59–33.69) | 72 | 996 | 208 |
| Interval | 73.81 (73.23–74.35) | 56 | 2364 | 288 |

Zero allocator calls were observed inside all timed batches on both
toolchains. Code size sums each wrapper and its specialized gravity symbol
up to the next symbol address. Frame size sums their concurrent explicit
stack reservations in the arm64 disassembly. These figures include
alignment and saved registers, exclude caller storage and shared helpers,
and provide neither peak stack nor whole-application size. There is no
caller-supplied scratch buffer. The observed variability and different
inlining across builds preclude choosing a winner by these timings.

The isolated lock resolves num-dual 0.16.0 without its default features,
num-traits 0.2.19 and the build dependency autocfg 1.5.2. All three declare
MIT or Apache-2.0 in Cargo metadata. The num-dual release requires Rust 1.89, above
the current 1.86 compatibility target. With the same manifest, a Rust
1.100 check for thumbv7em-none-eabihf failed in num-traits with missing
`std`. The selected configuration is a host candidate only. No portable
result follows for the local jet or interval arithmetic either. Before
adoption review source, notices, dependency provisioning, minimum compiler,
offline policy, allocations and target-specific evidence. The experiment
changes no workspace dependencies.

The small prototype uses `Copy`. For an owned precision type, evaluate
borrowed operands into explicit destinations with caller-managed temporary
storage, precision and rounding. Test aliasing, reuse and failures before
sharing that abstraction. The decimal reference is independent verification,
not an arbitrary-precision implementation of the Rust model. Reverting
the comparison directory and its documentation links removes the study.
