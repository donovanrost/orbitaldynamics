# Executive Summary

OrbitalDynamics combines reusable Rust engineering libraries with distributed
Elixir/OTP mission analysis and planning. Phoenix provides the user interface
and visualization. The [migration inventory](engineering_inventory.md) identifies
which calculations still run in Elixir and which Rust kernels still require a
native binding. The [GitHub roadmap](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22) tracks standalone Rust and ground parity.
See the [Ortzi architecture studies](../architecture/README.md) for design proposals.

The current project already covers the transparent LEO baseline: Cartesian state
vectors, epochs, frames, central bodies, scalar two-body/J2 propagation, opt-in
provider-backed two-body plus atmospheric-drag propagation, Nx/EXLA experiments,
reproducible study manifests, access windows, target
visibility, eclipses, mission-plan timelines, deterministic search, campaign
planning V1, rolling repair V2, and strategy comparison V3. The remaining work
is not one large rewrite. It is a phased expansion from thin, auditable models
into operationally useful planning products with stronger force models,
resource models, event refinement, optimizer contracts, validation evidence, and
scheduler-facing artifact boundaries.

This document defines the complete feature map for that arc. Status labels mean:

- `implemented`: present in the current repository in a usable form.
- `partial`: present, but intentionally thin or missing important maturity.
- `near-term`: required for the next practical implementation goals.
- `later`: useful for planner maturity after the LEO campaign loop is stable.
- `out of scope`: Cadence-owned, certification-owned, or intentionally outside
  this toolkit boundary.
