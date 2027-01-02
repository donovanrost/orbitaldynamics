# What to borrow from aerospace engineering tools

**Design study, January 2027.** Ortzi is a working name. The strongest
opportunity to test is whether an engineer can carry the same vehicle,
assumptions and evidence from a short Rust calculation into a coupled
simulation and a distributed planning decision. A rejected solver step or
retried job must never debit a battery or a recorder twice.

This is a review of public interfaces, examples and documentation. It
establishes design precedents. We have no comparative runtime measurements,
independent certification evidence or dependency adoption decisions from
this study. The experiments below are proposals. The [local gravity experiment](experiments/README.md) addresses only the smooth arithmetic in the first case.

## How engineers enter the system

**Lox** offers a [single Rust entry point](https://docs.rs/lox-space/latest/lox_space/)
that re-exports selected libraries and a prelude. Its
[orbit API](https://docs.rs/lox-space/latest/lox_space/orbits/index.html)
parameterizes state by representation, origin and frame. A useful Ortzi
experiment is to compare a short public import path with direct use of the
same underlying libraries. Require both to produce the same state type.
Measure what each brings into a downstream build. The existing workspace
audit constrains Cargo features, so test the interface before choosing
a packaging mechanism.

**Sidereon** documents a [Rust core, a user-facing Rust library and bindings](https://github.com/neilberkman/sidereon/blob/main/README.md)
including Elixir. Its maintainers describe coordinated release versions,
parity review and fixtures with recorded provenance. That is a concrete
precedent for checking what crosses each language boundary. Give each
supported ground operation a common example, an invalid input and an
independent reference. A successful Rust test alone cannot detect a swapped
row or a unit conversion in a binding. Coordinated versions would simplify
compatibility tracking but could tie library releases to every client.

**GMAT** makes the mission procedure visible. Its
[station-keeping example](https://github.com/nasa/GMAT/blob/main/application/samples/Ex_LEOStationKeeping.script)
defines resources, propagates to conditions and invokes a targeter inside
a conditional sequence. Preserve this distinction in the workbench. An
engineer should be able to inspect a selected model, the condition that
triggered a maneuver evaluation and the result of the solve. Keep approval
and scheduling decisions with the ground workflow.

## What belongs in a foundation

**Nyx, ANISE and hifitime** illustrate direct reuse at different depths.
[Nyx](https://github.com/nyx-space/nyx/blob/master/nyx-core/Cargo.toml)
depends directly on both libraries. [ANISE](https://github.com/nyx-space/anise/blob/master/anise/Cargo.toml)
also uses hifitime. ANISE's [frame](https://docs.rs/anise/latest/anise/frames/struct.Frame.html)
distinguishes ephemeris and orientation identifiers. Its
[almanac](https://docs.rs/anise/latest/anise/almanac/struct.Almanac.html)
provides data for transformations. The
[Nyx dynamics interface](https://docs.rs/nyx-space/latest/nyx_space/dynamics/trait.Dynamics.html)
exposes state context, equations of motion and a dual evaluation path.
The composition author still has to reconcile state layout and time.

Ortzi should evaluate each boundary separately. A duration consumer should
be able to avoid an ephemeris loader. An orbit consumer may need both.
[hifitime durations](https://docs.rs/hifitime/latest/hifitime/struct.Duration.html)
represent whole nanoseconds. Test conversion of the existing split epoch
labels including subnanosecond residues before choosing a time provider.
Storage resolution alone says little about the accuracy of time conversion.
An observational tolerance cannot authorize rounding that changes which
side of an expiry boundary a sample occupies.

**Orekit** exposes ordinary and field-valued evaluations in its
[force model interface](https://test.orekit.org/site-orekit-latest/apidocs/org/orekit/forces/ForceModel.html).
A discontinuous force supplies detectors to the propagator. Its
[data context tutorial](https://test.orekit.org/site-orekit-tutorials-14.0/tutorials/data-context.html)
compares time and frame results under two different data configurations.
Use a simple default calculation with a recorded data selection, and let
specialists supply the same inputs explicitly. Each force should declare
its switching conditions. A local derivative inside a smooth segment
does not establish the sensitivity of the event time.

**TMPL** advertises configurable propagation, analytical partial derivatives,
state transition matrices, estimation and event location on its
[product page](https://tmpl.turionspace.com/products). Treat that as a
useful description of a workflow to reproduce. An analyst should be able
to trace a covariance result back to the exact trajectory, force selection
and partials. The vendor description does not establish numerical accuracy,
timing or embedded suitability for a particular target.

## Who advances state

**Tudat** distinguishes [environment settings from instantiated bodies](https://docs.tudat.space/en/latest/user-guide/state-propagation/environment-setup.html).
A model may depend on properties supplied by another body. For Ortzi,
resolve the required providers and their coverage when preparing a run.
A low-fidelity configuration might supply fixed solar power. A detailed
one might require panel geometry, temperatures and a Sun ephemeris.
Report missing inputs and record the chosen assumptions before execution.
Reject an unresolved feedback loop unless a named solver owns it and
defines convergence and failure behavior.

**Basilisk** separates [scheduled work from contributions to integrated dynamics](https://avslab.github.io/basilisk/develop/Learn/makingModules/writingEffectors.html).
A force may be evaluated repeatedly during one scheduler interval.
A state effector can contribute coupled state derivatives to the parent
integrator. **Brahe** exposes [detector processing and reset behavior](https://docs.rs/brahe/latest/brahe/events/traits/trait.SEventDetector.html)
alongside crossing detection and callbacks. Together these suggest three
operations for an Ortzi prototype. Evaluate a candidate state, locate the
next transition, then commit accepted effects once. Checkpoint the event
history needed to distinguish an already handled crossing from a new one.

The [FMI specification](https://fmi-standard.org/docs/3.0.2/) distinguishes
models whose importer integrates the equations, co-simulation components
that advance internally, and partitions activated by a scheduler. Classify
each proposed extension by who advances time and whether it can restore
state. A component with irreversible side effects cannot safely participate
in speculative evaluations. No interchange format is required to test this
distinction.

**F´** provides a [topology integration test](https://fprime.jpl.nasa.gov/latest/FppTestProject/FppTest/topology/main/)
that exercises typed and serialized ports between sender and receiver.
Use that testing pattern for the portable boundary. Drive a bounded
algorithm first with typed input and then through recorded messages.
Keep clocks, hardware, recovery and command authority outside the
algorithm. Message agreement provides no hardware timing or flight claim.

## Three experiments to discriminate between designs

1. **One orbit, two callers.** Give an external Rust developer a gravitational
   parameter, a dated off-axis state and a duration. Compare direct library
   imports with a small convenience API. Require the default calculation to
   hide scalar and backend selection. Have an advanced caller request the
   acceleration Jacobian from the same force expression. Compare with the
   analytic gradient and check dimensions. Intentionally reverse a static
   transform and mismatch a dynamic origin. Record compiler diagnostics,
   runtime refusals, dependency closure, binary size and execution cost.
   Prefer the simpler public surface only if both callers retain the same
   physical meaning and error behavior.

2. **One spacecraft, two fidelities.** Start with the two dated arcs from
   `examples/propagation_replay_consumer`. Substitute a detailed solar model
   for a declared supply. Freeze the common vehicle data, frame, epoch and
   load schedule. Compare model-specific energy balances and the first
   reserve crossing with independent references. Expect different physical
   predictions. Reject silent substitution, missing coverage and any run
   that cannot explain its fidelity selection. Force a rejected integration
   step and a restart at the crossing. Require the same committed event
   sequence and debit count as an uninterrupted run of that configuration.

3. **One decision, multiple execution paths.** Reuse the shortened grant
   from `examples/contested_schedule_consumer` in standalone Rust and through
   the existing public ground API locally and on two loopback workers.
   Change completion order and repeat a failed input. Check 15 MB delivered
   and 235 MB retained against the calendar and an independent ledger.
   Reject a mismatched build or stale result. Separate packing, kernel,
   transfer and aggregation costs. A loopback trial leaves physical
   multi-host scaling unresolved.

Before each experiment, freeze inputs, tool and dataset revisions,
conventions, error budgets and the independent calculation. Compare exact
decisions and follow the existing numerical identity policy for matching
builds. Record the first divergence and the cost of reverting. Keep the
existing execution path available until the alternative passes. Any
proposal to adopt a provider also needs a license, offline operation,
target compatibility and maintenance review.
