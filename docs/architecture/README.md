# Ortzi product architecture

**Ortzi is the working name for a family of aerospace engineering libraries
and applications.** The design goal is to carry spacecraft definitions,
physical assumptions and verification evidence from an early trade study to
distributed planning and bounded onboard simulation. OrbitalDynamics remains
the repository. Existing ground package names and unmoved Rust names stay in place.

## Working on Ortzi

Use the [Ortzi tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Ortzi+%E2%80%94+Product+development+and+scientific+foundations%22)
for scope, priorities, dependencies, blockers and completion. Follow the
domain epic to an open child and read its discussion before choosing work.
This guide records decisions, reproducible evidence and limits. It does not
schedule a release.

**Active development.** Build Rust families from the foundations upward.
Quantities, time, moving frames, a shared point-mass law and the
[standalone host orbit SDK](../rust.md#dated-point-mass-orbits) are in use
by Cargo callers. Keep each family independently usable without a ground
runtime and private pending release review.

Each family owns legacy cleanup within its approved scope.
Trace Rust and Elixir callers first. Consolidate overlapping implementations,
move supported Rust callers together where safe and retire superseded
packages once their callers move. Include affected binding builds, imports,
standalone examples, independent checks and rollback. Record retained
interfaces, owners and reasons in the cross-family review. Leave unrelated
packages and callers in place.

**Ground migration remains paused.** A scoped Rust path or binding update
does not authorize switching production algorithms or moving ground
calculations out of Elixir. Those changes require a
separate decision recorded on the [migration tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22).
Preserve public ground APIs, distributed Elixir/OTP execution, artifact
identity, replay, retry and resume behavior, and independent references.

**Research holds remain in place.** Preserve the unfinished moving tracking
study while it is paused. Combined observation replay requires both the
tracking bound and the changing-field camera study to pass at the same
uncertainty levels. Meeting research criteria alone does not restart a study.
Simulation and shadow decisions confer no operational authority.

**Before implementation or prototyping**, trace actual callers, ownership,
dependencies, data flow, duplicated logic and independent checks. Compare
the current structure with the strongest viable alternative, including
adoption and interoperability. Apply the
[scientific API requirements](../rust_foundations.md#scientific-api-requirements).
On the owning issue, explain the choice, what must come first, what belongs
in the change and what can wait. Explain why if no prior refactor is needed.
Resolve prerequisites before building on them. Revisit the decision if new
evidence or a rebase changes its assumptions. At review, check the result
against the intended structure and record remaining debt.

**Before a new experiment**, identify an unresolved question that could
materially change a specific implementation decision. Use existing evidence
first. Proceed only if the question remains open. Record the decision,
options, a concrete test case that distinguishes them and a stopping
criterion on the issue before starting. Follow the
[comparison guidance](#evidence-and-open-decisions) and
[independent checks](experiments/README.md#independent-checks-before-comparing-backends).

## What should work independently

| Product and user | Smallest useful result | Boundary to preserve |
| --- | --- | --- |
| Rust SDK for an engineer | Propagate a dated orbit from typed inputs. Request sensitivities from the same force law. | A normal Cargo caller supplies no derivative seeds or execution backend. Reject incompatible states. |
| Simulation environment for a systems engineer | Replay a vehicle under a changed power model and explain the first reserve violation. | Keep scenario inputs separate from mutable state. A rejected trial cannot consume energy or service. |
| Mission planner for operations | Repair a schedule after a shortened contact and reconcile delivered data with the recorder. | OTP owns distributed work, approval, durable history, recovery and public ground APIs. Retry must preserve accepted results. |
| Portable libraries for a flight software engineer | Replay a bounded navigation or resource decision from timestamped measurements. | Explicit storage and clocks. Invalid or stale evidence inhibits a recommendation. Ground truth and command authority stay outside the algorithm. |
| Workbench for an analyst | Inspect why a plan changed, including model versions, assumptions and uncertainty. | Phoenix displays the same computed evidence. It must identify missing or incompatible results without recomputing the physics. |

These are design targets. The [current component matrix](../feature_set/engineering_progress.md)
distinguishes production ground calls, standalone examples, optional paths
and outstanding work. The [fixed observation review](../feature_set/fixed_advisory_integration.md)
limits autonomy claims to the tested simulation. An embedded build does
not establish timing, safety or qualification.

## A reference mission for design review

Consider an imaging spacecraft whose contact may be shortened after its
observations are scheduled. Can the engineer trace a change in the plan back
to physical evidence, and reproduce the decision after a restart?

1. **Prepare the vehicle.** Bind a configuration revision, a dated state
   with origin and axes, a solar source, battery and recorder limits,
   pointing constraints and a schedule. Record table versions, units and
   validity spans. Reject inconsistent clocks or missing coverage.
2. **Change the model.** Replay a declared power history and a detailed
   panel under the same orbit and loads. A different first reserve crossing
   can be physically correct. Compare each result with its own balance and
   record which assumptions caused the difference.
3. **Change the grant.** Replan from the last confirmed state. A shorter
   contact can reduce forecast delivery. Keep requested, allocated and
   confirmed service distinct. Refuse an observation if it depends on
   unconfirmed free space.
4. **Interrupt and resume.** Reject an integration trial, then repeat a
   worker result after a checkpoint. Check that the accepted event history,
   energy balance and recorder debits match uninterrupted execution of the
   same configuration. Show the operator the first divergent input.
5. **Replay advice.** Supply the portable decision with independent
   measurement and service evidence. Conceal future service and simulated
   truth. An expired estimate or ambiguous restart must remain diagnosable.

The [dated propagation](../../examples/propagation_replay_consumer/README.md),
[contested calendar](../../examples/contested_schedule_consumer/README.md)
and [fixed observation](../../examples/fixed_observation_consumer/README.md)
are separate witnesses. Their vehicles, time bases and grants differ.
Combining them requires a shared fixture and explicit conversions. The
end-to-end scenario above is a proposal.

## Proposed dependency boundaries

| Responsibility | Provides | Must be usable without |
| --- | --- | --- |
| Scientific foundations | Quantities, chronology, numerical operations, rotations and typed transformations | A vehicle, ephemeris loader, simulation clock or ground runtime |
| Environment and engineering models | Prepared sources, trajectories, sensors, spacecraft behavior and algorithms | A specific scheduler, UI or persistence backend |
| Model composition and execution | Coupling, integration, time advancement, accepted transitions and replay | An implicit system clock or an assumption that every trial commits |
| Applications and adapters | User workflows, data ingestion, binding, publication and hardware integration | Reimplementing shared calculations |

Dependencies follow the capabilities a caller needs. Portability is a
separate constraint across these boundaries. A portable estimator can use
prepared measurements without the host observation model. A host simulator
can reuse that estimator while keeping the simulated truth private.
Preserve the existing rule against portable dependencies on host libraries.

**Proposed state contract.** A model declares the data it needs and proposes
an effect for a supplied time and state. The solver may evaluate repeatedly
or move backward on a trial. The owner of an accepted transition records
which effect took place. A checkpoint must identify the accepted time,
state, input revisions and already applied effects. OTP still controls
durable publication, retries and rejection of obsolete results. This design
needs tests for coupled loops, incompatible clocks, missed updates and
failure between acceptance and publication.

**Library identity.** Use a Basque name for a family when it has a coherent
standalone use, release boundary and audience. Use descriptive English
names for constituent crates and functions. The portable packages are
`neurri` for quantities and `denbora` for time. Ardatz is the working name
for frames and spatial mathematics. Izar remains a candidate for astronomy.
[Ebazle](solvers.md) is the provisional name for numerical methods.
Follow the [Rust admission rules](../rust.md#crate-inventory).
Use one root workspace and lock. Put the primary in `crates/<family>/`
and real companions in `crates/<family>/<family>-<component>/`. Omit
`orbital_` on new or reorganized libraries and record Mix ownership
separately in [the inventory](../../crates/members). These names imply no
package reservation, release, publication or dependency adoption.

## Evidence and open decisions

- [Aerospace ecosystem comparison](aerospace.md) examines independent APIs,
  model ownership, data contexts, events and interoperable execution.
- [Scientific computing options](numerics.md) compares candidates, target
  limits, analytical checks and an isolated matrix build.
- [Numerical solvers](solvers.md) identifies the first shared root finder
  and the conditions for separating adaptive integration from orbit models.
- [Arithmetic experiment](experiments/comparison/README.md) compares second derivatives,
  interval bounds and sensitivity at battery saturation on a host.
- [Physical quantities and replay](quantities.md) compares role types, unit
  libraries and typed sensitivities at the resource and gravity boundaries.
- [Time and chronology](chronology.md) compares split epochs and hifitime,
  including civil leaps, clock correlation and navigation expiry.
- [Frames and kinematics](frames.md) compares typed and runtime frame
  identities on a moving station and a mounted sensor.
- [Typed orbit SDK](sdk.md) compares a single import with direct solver
  composition, including a custom force and dated local derivatives.
- [Workspace and ground boundaries](boundaries.md) measures the dependency
  graph and follows propagation and resource projection through real callers.
- [Gravity experiment](experiments/README.md) tests how much arithmetic can
  be shared before selecting a backend or exposing a generic public API.

The typed orbit experiment tests conventions, precision and solver defaults.
If a library boundary remains undecided after that study, a coupled resource
history can expose discontinuities, feedback and side effects that a smooth
force calculation cannot.

Apply the [experiment rule](#working-on-ortzi) to any such comparison.
When dependency adoption is the open decision, evaluate candidates in
isolation under the [existing build and ownership rules](../rust.md).
Record alternatives, real callers, prerequisite refactors, dependency and
license implications, offline builds, target limits, independent checks,
cost and rollback on the owning issue.
A selected dependency may require an explicit workspace audit change.

Before proposing a production switch, map each affected implementation to
a supported disposition and explain what happens to callers, evidence and
old checkpoints. Keep independent references and rerun the same public
ground workflow locally and with worker loss. A prototype by itself grants
no production or operational authority.
