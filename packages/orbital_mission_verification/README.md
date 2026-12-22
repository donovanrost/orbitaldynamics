# orbital_mission_verification

Namespace `Orbital.MissionVerification`.

The independent N-version plan checker and its `orbital.mission.validate` task. It depends on no engine or reference module, so the package graph enforces its independence; cross-check tests that run engine and checker together live in `orbital_bench`.

## Site irradiance

Call `Orbital.MissionVerification.PlanValidation.SiteIrradiance.verify(mission, report)`
with the reference mission and its decoded plan. The result is `:ok` or
`{:error, reason}`. Snapshot validation invokes the same check for illumination.
It matches each contributor to a booking and its payload, reconstructs disk
coverage by adaptive quadrature on perpendicular chords, and checks the
one-second sample grid, sums, interval credit and time-weighted statistics.
The independent calculation takes range, ground cosine and transmitted
power from the recorded inputs. It does not propagate orbits or infer
pointing from attitude telemetry.

For continuous illumination, `verify/2` accepts an accurate report of
unmet service. `SiteIrradiance.strict/2` additionally rejects any rejected
or unmet coverage request. The checker reconstructs the eligible shell
limit from the geodetic site, tests saved Sun-vector brackets and their
direction, and checks that truncations and effective components partition
the requested interval. For paired solar windows it checks each child
anchor and requested pair, sweeps their endpoints to reconstruct the
union, and verifies every connected partition and the requested-time
denominator separately. It takes the mission’s target and budgets as
inputs. Profile selection and source validation belong to the reference
adapter. This tests internal consistency. It cannot certify
the ephemeris, the enclosing radius between samples or a missing crossing.

The checker reconstructs membership at each booking boundary and uses
the checked endpoint sums to rebuild the gap list, durations, overlap,
minimum margins, surplus beam-seconds, acceptance and credit. It checks
incoming transition membership and phase timing against tracking start
when attitude evidence is present. The planner performs the full slew,
path and resource evaluations. See the [coverage rules](../orbital_mission_analysis/docs/mission_planning/reference_missions.md#continuous-illumination).

## Hardware replay

The checker resolves selected facts from the snapshot's pinned records and
bindings. It reconstructs battery and panel configuration, recorder limits,
wheel axes in installation order, thermal inputs, payload parameters and mode
loads. It checks payload ownership on each activity and compares effective
initial states with the execution ledger. The operations checker also compares
hardware and provenance across parent edges.

`trusted_by_digest` identifies the mass budget and selected dry mass, fidelity
and curation, and document references. Their derivations
and the referenced document bytes are outside independent replay. A content
digest checks consistency. To detect a complete rewrite of a baseline, retain
its original ID separately.

Each expected battery reports `generation_basis`. For `declared` power, the
checker integrates constant or piecewise-constant watts. For `saved_evidence`,
it uses recorded panel incident power and visibility, checks fixed irradiance
against panel area and incidence cosine, and recomputes electrical conversion
and clipping. Panel factors are independently derived from the efficiency
measurement boundary, temperature coefficient, service age and declared life
losses. It checks each cadence separately and uses the finest cadence
at handoff. Orbital geometry, eclipse timing and Sun distance remain external.
See the [accounting guide](../orbital_mission_analysis/docs/mission_planning/independent_plan_validation.md).

## Main modules

- `Orbital.MissionVerification.PlanValidation.Checker`, `Reader`, `Report`
- `PlanValidation.Battery`, `Coverage`, `Thermal`, `Wheels`, `Commands`, `ResourceTimeline`, ...
- `mix orbital.mission.validate`

## Workspace dependencies

`orbital_foundation`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

None registered or consumed.

## Tests

```sh
tools/gate orbital_mission_verification
cd packages/orbital_mission_verification && mix test
```

`Orbital.MissionVerification.PlanValidation.Budget.verify(inputs, report, budget)` checks an authored study budget against saved recorder samples, contact bindings and independently inverted FIFO curves.
