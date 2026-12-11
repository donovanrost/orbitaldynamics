# Composable numerical propagation

The four scalar presets use the same Cartesian integration engine. Select a
preset for its established validation envelope and trajectory evidence. To
supply an ordered force list directly, call the numerical propagator.

```elixir
alias Orbital.Astro.ForceModels.AtmosphericDrag
alias Orbital.Astro.Propagators.Numerical
alias Numerical.{Gravity, Packed, RK4}

forces = [{Gravity, [degree: 2, order: 0]}, {AtmosphericDrag, []}]
integrator = {RK4, [max_step_s: 10.0]}
{:ok, trajectory} = Numerical.propagate(scenario, forces, integrator)
```

Gravity includes the central attraction. Degree zero gives point-mass gravity.
Degree two, order zero includes the J2 perturbation and assumes the inertial
z axis is the body pole. Each contribution returns acceleration in km/s².
The engine adds the vectors in configuration order. A force module implements
`Orbital.Astro.ForceModels.Force`. Its preparation callback receives the
configuration and scenario template once per configuration row. Supply immutable
environment inputs there. Each evaluation receives absolute seconds since J2000
on the declared time scale, Cartesian position and velocity, and an optional
stage environment (currently nil). Return a vector or a typed error. Describe
the prepared assumptions and estimable parameters separately for evidence.

RK4 supports fixed steps and adaptive step doubling. Steps restart at each
output and impulsive burn. A replacement integrator implements
`Numerical.Integrator` and returns its controller state after each interval.

## Indexed batches and continuation

```elixir
descriptor = Numerical.descriptor(scenario)
row = %{scenario: scenario, forces: forces, integrator: integrator}
work = [{0, 0, 0, 2}]
{:ok, [{:ok, first}]} =
  Numerical.propagate_many(descriptor, [row], [scenario.initial_state], work)

{:ok, [{:ok, next}]} =
  Numerical.propagate_many(descriptor, [row], [scenario.initial_state],
    [{0, 0, 2, 1}], checkpoints: %{0 => first.checkpoint})
```

A work item selects a state, a configuration, the first output sample index,
and an output count. All indices start at zero. The configuration template
supplies the spacecraft, central body, maneuvers, duration and output cadence.
The indexed state supplies the actual starting position, velocity and epoch.
Absolute burn epochs must fall within that trajectory. The descriptor binds
the central body and origin, J2000-axis frame, epoch scale, units and layout
version. A caller transforms states into this frame and scale before packing.

A call accepts at most 8,192 states, 4,096 configurations, 4,096 work items
and a total of 65,536 requested output epochs. Work indices, table sizes and
the output budget are checked before integrating. Results retain work order,
including duplicates. A failed trajectory returns `{:error, reason, checkpoint}`.
The checkpoint is nil until the first successful output. The successful prefix
can be requested again. Treat checkpoints as opaque. Pass the original state,
configuration and descriptor when continuing at the next sample index. The
checkpoint retains the absolute epoch, elapsed time on the original mesh,
remaining burns and controller statistics. Sharding at an output boundary
reproduces the complete run bit for bit, including the fractional last sample.

The Elixir runner executes sequentially. The caller owns the immutable input
and output and can cancel between bounded calls. The supported output selection
is `outputs: [:state]`. The reserved STM field is nil. A request for an STM
returns `{:error, {:unsupported_output, :stm}}`.

## Packed layout version 1

```elixir
{:ok, states, jobs} = Packed.encode(descriptor, [scenario.initial_state], work)
{:ok, result} = Packed.propagate_many(descriptor, [row], states, jobs)
```

| Buffer | Big-endian fields in storage order |
| --- | --- |
| Input or output state | Seven IEEE 754 f64 values. Absolute seconds since J2000, x/y/z in km, then vx/vy/vz in km/s. |
| Work | Four u32 values. State index, configuration index, first sample index and sample count. |
| Output status | One byte per work item. One indicates valid states, zero indicates a failure. |

Output states are contiguous in work order, then increasing sample index.
A failed item occupies its requested number of zero-filled rows. Ignore those
rows and read the indexed reason and checkpoint. Configuration rows and the
checkpoint side table remain Elixir terms. Output buffers use the caller's
descriptor. The same Elixir runner computes both layouts, so binary64 inputs
require exact equality for scalar, term and packed states. External-reference
comparisons use the tolerance of the corresponding force-model envelope.
