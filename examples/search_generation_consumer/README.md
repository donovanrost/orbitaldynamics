# Deterministic search and ranking

Run `tools/check_rust_consumers` from the repository root for local paths
or `tools/check_rust_consumers --git` for a pinned local commit. The helper
copies this application to a temporary directory and adds both dependencies
to `Cargo.toml.in`. It provisions the Git source once and runs the locked
application offline. Rust 1.91 and a host linker suffice.

The [caller](src/main.rs) sorts priority before slots. Reducing priority
would cross the minimum, leaving a gap at generation one. The objective
is ten times priority plus fifteen times slots. A two-slot grant excludes
the highest raw score. Ranking maximizes among eligible rows.

| Generation | Priority | Slots | Score | Eligible |
| --- | --- | --- | --- | --- |
| 0 | 1 | 2 | 40 | Yes |
| 2 | 2 | 2 | 50 | Yes |
| 3 | 1 | 1 | 25 | Yes |
| 4 | 1 | 3 | 55 | No |

Generation two wins by ten over the seed. The second example pairs offsets
of 55 and 60 seconds with along-track changes of 5 and 10 m/s in that
order at each epoch. Rust returns one-based indices. The application owns
the values, frame, epoch and policy. Neither example makes a reservation.
