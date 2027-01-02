# Product Thesis

[Ortzi](../architecture/README.md) is the working name for an ecosystem
of reusable aerospace engineering libraries, simulation, distributed planning,
bounded onboard algorithms and an engineering workbench.

Within that ecosystem, OrbitalDynamics should be the mission-analysis and planning engine that can
answer, explain, reproduce, and compare operational plan options for the scheduler.
Cadence should own user workflow, approvals, command/contact execution, realized
operations, and durable operational audit trails.

Rust is the engineering platform. Portable libraries implement bounded
spacecraft algorithms and host libraries implement physics, simulation and
planning algorithms. A developer should be able to assemble a useful application
from those libraries with Cargo alone. Elixir/OTP owns distributed execution,
public APIs, workflows, persistence and evidence. Phoenix presents the results.

The [GitHub roadmap](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22) tracks the paused engineering migration.
Retain supported ground APIs. Preserve independent
references, assumptions, provenance, model limitations and validation evidence.
The [research decision](shared_rust_and_flight.md) limits onboard work to the
tested scope. Ground planning remains useful without a flight target.
