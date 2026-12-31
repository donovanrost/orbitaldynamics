# Repair objectives from supplied decisions

A held activity is worth 5 and a downlink is worth 10. Withdrawing the
100–160 s grant leaves two alternatives that both start at 700 s. Each
retains 15 points and costs 100 for one change, 6 for moving 600 seconds
and 2 for stale evidence. They tie at −93. With no viable grant, cancellation
leaves only the held activity and costs one change, for −95 with fresh evidence.
The caller supplies the actions and evidence. Scoring neither selects nor
authorizes a replacement.

Run `tools/check_rust_consumers` from the repository root for local paths
and `tools/check_rust_consumers --git` for the committed revision. Both run
offline after provisioning. For an independent Rust 1.91+ application copy
`src` and `Cargo.toml.in` (as `Cargo.toml`) to an empty directory and append
one dependency under `[dependencies]`, substituting your checkout or revision.

```toml
orbital_replanning_repair = { path = "/absolute/path/to/crates/orbital_replanning_repair" }
# Or use a repository containing the crate
# orbital_replanning_repair = { git = "file:///absolute/path/to/repo", rev = "full-commit-id" }
```

Run `cargo fetch` once and then `cargo run --locked --offline`. The only
transitive library is Campaign strategy for checked arithmetic.
