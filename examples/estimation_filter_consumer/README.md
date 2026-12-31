# Ground measurement updates

The [standalone application](src/main.rs) checks two scalar measurements of a
constant quantity at the same epoch. The first lies exactly on the NIS gate.
The second uses the first posterior as its recorded prior. The combined
estimate agrees with a separate sum of information weights to 1e-12.
Replay stops at the first singular innovation, even before a later bad shape.

With Rust 1.91 or newer, run `tools/check_rust_consumers` from the repository
root for local paths and add `--git` for the committed revision. For just
this example, start at the repository root and run

```sh
work=$(mktemp -d)
cp -R examples/estimation_filter_consumer/src "$work/"
cp packages/orbital_estimation/test/fixtures/filter_update.txt "$work/"
cp examples/estimation_filter_consumer/Cargo.toml.in "$work/Cargo.toml"
printf 'orbital_estimation_filter = { path = "%s/crates/orbital_estimation_filter" }\n' "$PWD" >> "$work/Cargo.toml"
(cd "$work" && cargo generate-lockfile --offline && cargo run --locked --offline)
```

The [shared table](../../packages/orbital_estimation/test/fixtures/filter_update.txt)
contains one case per line. Fields are name, mode, state length n, measurement
length m, prior width p, dense noise width q (ignored for design), gate
(`-` disables editing), mean, prior root, design or projected columns,
residual, noise, decision, returned mean and root, innovation covariance,
packed innovation root, NIS and whitened residual. Each numeric array uses
concatenated 16-digit binary64 hex words in row order. Design noise and
innovation roots omit entries above each diagonal. These are exact parity
cases from [Elixir](../../packages/orbital_estimation/test/support/frozen_algebra.ex).
The [ground contract](../../docs/rust.md#ground-filter-updates) explains
why the caller supplies each prior.
