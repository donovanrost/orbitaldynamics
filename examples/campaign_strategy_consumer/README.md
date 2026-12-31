# Strategic branch scoring

Run `tools/check_rust_consumers` from the repository root. Add `--git` to
provision the current commit from local Git and run offline. The example
depends only on the Campaign strategy and feasibility libraries and
Optimization ranking. To use it independently, copy `src` and rename
`Cargo.toml.in` to `Cargo.toml`. Append these entries under
`[dependencies]`, adjusting the checkout path.

```toml
orbital_campaign_strategy = { path = "/checkout/crates/orbital_campaign_strategy" }
orbital_campaign_feasibility = { path = "/checkout/crates/orbital_campaign_feasibility" }
orbital_optimization_ranking = { path = "/checkout/crates/orbital_optimization_ranking" }
```

Run `cargo generate-lockfile --offline` followed by `cargo run --locked --offline`.
For Git, replace each path with the same `git` URL and full `rev` and run
`cargo fetch` once before the locked offline run.

Three branches propose observations. Each gets coverage, fuel and balance
credit, one generic risk debit and probability 0.5. No downlink is yet
scheduled. All three retain 60% charge against a 50% floor. The separate capacity check tests a proposed future grant.
The 22-point branch fails both thresholds. Two 12-point branches clear
75% completion and tie on score. Equal generation keys give the strategy
ID tie break, so `alpha` wins. At 100% no branch qualifies.

See [the scoring contract](../../docs/rust.md#strategic-branch-scoring)
for numeric bounds and the ground caller.
