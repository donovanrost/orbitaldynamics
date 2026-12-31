# Contested contact network

The [application](src/main.rs) consumes the same [network input and expected
evidence](../../packages/orbital_contacts/test/fixtures/network.txt) as the
ground tests. It needs a host Rust toolchain (1.91 or later) and a linker.
From the repository root, run just this application with a local dependency.

```sh
root=$(pwd)
app=$(mktemp -d)
cp -R examples/contact_network_consumer/src "$app/"
cp packages/orbital_contacts/test/fixtures/network.txt "$app/"
cp examples/contact_network_consumer/Cargo.toml.in "$app/Cargo.toml"
printf 'orbital_contacts_network = { path = "%s/crates/orbital_contacts_network" }\n' "$root" >> "$app/Cargo.toml"
(cd "$app" && cargo generate-lockfile --offline && cargo run --locked --offline)
```

For an exact Git revision, use a fresh app directory and replace the last
two commands with the following. Only provisioning needs access to the source.

```sh
printf 'orbital_contacts_network = { git = "file://%s", rev = "%s" }\n' "$root" "$(git rev-parse HEAD)" >> "$app/Cargo.toml"
(cd "$app" && cargo fetch && cargo run --locked --offline)
```

The repository's `tools/check_rust_consumers` and `tools/check_rust_consumers --git`
also run this case and audit its dependency tree.

## Replay

All offsets are seconds from one common epoch. Node and link indices follow
ascending identifier bytes. Each two-letter link names its endpoints in
forward order. Each node has one optical and three RF slots. Optical acquisition
takes one second. The zero weight excludes a pair from selection. A deferred
candidate supplies both directions when requested. Its exact duplex score
ties a weighted competitor at time zero. The smaller identifier wins.
Preemption at four seconds cuts the route until acquisition completes at five.

Each flow uses source `a` and sink `g`. The application sorts by release,
descending priority and identifier before booking. It checks each bundle's
actual hops, first and last arrival, mean latency weighted by bits and completion
latency. A missed deadline reserves nothing. The smaller final bundle can still
fit when a full bundle fails. Residual volume counts **all** unbooked service,
including time before release. It is not a guarantee of future capacity.

Rebuild a plan from rows and a new ledger for an independent replay. A declared
chain checks assigned service without taking reservations. A lazy caller may
need to resolve skipped windows on a missing hop to distinguish unassigned
service. The ground API performs that check in Elixir. No live handles, resolver
functions, worker metadata or durable commitments appear in the fixture.
