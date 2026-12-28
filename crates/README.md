# Reusable Rust libraries

Each directory matches its Cargo package name. Run `cargo test --locked --offline`
from the repository root. The [member list](members) records class, Mix owner,
minimum Rust and directory. See the [inventory](../docs/rust.md#crate-inventory)
for library entry points and [standalone examples](../docs/rust.md#use-from-another-cargo-project)
for the portable controller and host astronomy libraries.

Portable libraries use `no_std` and compile for Thumb. Host libraries use the
ground math profile. The observation harness stays with the bench package.
