# Product Thesis

OrbitalDynamics should be the mission-analysis and planning engine that can
answer, explain, reproduce, and compare operational plan options for the scheduler.
Cadence should own user workflow, approvals, command/contact execution, realized
operations, and durable operational audit trails.

Rust is the engineering platform. Portable libraries implement bounded
spacecraft algorithms and host libraries implement physics, simulation and
planning algorithms. A developer should be able to assemble a useful application
from those libraries with Cargo alone. Elixir/OTP owns distributed execution,
public APIs, workflows, persistence and evidence. Phoenix presents the results.

The [GitHub roadmap](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22) prioritizes moving existing engineering
calculations out of Elixir while retaining supported APIs. Preserve independent
references, assumptions, provenance, model limitations and validation evidence.
The [research decision](shared_rust_and_flight.md) limits onboard work to the
tested scope. Ground planning remains useful without a flight target.
