# orbital_astro

Namespace `Orbital.Astro`.

Astrodynamics: environment and frame providers, force models, the propagator behaviours and registry, scenarios and the concurrent scenario runner, surface-site access geometry and spherical-scene helpers. Starts `Orbital.Astro.ScenarioSupervisor`.

## Main modules

- `Orbital.Astro.Scenario`, `Orbital.Astro.ScenarioRunner`, `Orbital.Astro.ScenarioSupervisor`
- `Orbital.Astro.Propagator`, `Orbital.Astro.BatchPropagator` and the `Propagators.*` implementations (`TwoBody`, `J2`, `J2Drag`, ...)
- `Orbital.Astro.Environment`, `FrameTransform`, `ForceModels.*`
- `Orbital.Astro.AccessGeometry`, `SphericalScene`, `InputIntegrity`

## Earth orientation

`EarthOrientation` implements the CIO-based GCRF to ITRF chain using IAU 2006 precession,
IAU 2000A nutation adjusted for IAU 2006, observed celestial pole offsets, Earth rotation
angle and polar motion. Supply EOP at the instant of the state. All six values are required.
`eci_j2000` denotes EME2000 and includes the fixed frame bias when transformed to ITRF.
The provider-defined body-fixed frame retains its own rotation policy.

```elixir
alias Orbital.Astro.{EarthOrientation, FrameTransform}
alias Orbital.Astro.EarthOrientation.{CIPTable, Parameters}
alias Orbital.Foundation.{CentralBody, Frame}

{:ok, eop} = Parameters.new(%{
  ut1_utc_s: -0.072073685, xp_arcsec: 0.0349282, yp_arcsec: 0.4833163,
  dx_mas: 0.1750, dy_mas: -0.2259, lod_s: 0.0
})
{:ok, result} = FrameTransform.transform(state, Frame.itrf(), CentralBody.earth(), eop)

{:ok, table} = CIPTable.build(start_tt_seconds, stop_tt_seconds)
{:ok, rotation} = EarthOrientation.rotation(state.epoch, eop, table)
{r, v} = EarthOrientation.state(rotation, state.position_km, state.velocity_km_s, :forward)
```

The lean example takes a GCRF state. Use `EarthOrientation.from_eme2000/1` before applying
the rotation to an EME2000 state. Use `:inverse` for the opposite direction, or use
`{:iers, eop, table}` as the facade's fourth argument to retain evidence. For the pure
GCRF ↔ EME2000 bias pass `:frame_bias`. State epochs retain their input scale.
TT drives precession and nutation. UT1 drives Earth rotation. Substituting TDB for TT
introduces a periodic time difference of up to about 1.7 ms. Substituting TT for UT1 in
recent decades introduces about 69 seconds, or roughly 32 km of equatorial rotation.

The default table interpolates nominal X, Y and s on a four-hour TT grid. In a 366-day
comparison the observed maximum component error was 3.4e-15 rad across 1,468 epochs.
Each rotation applies the supplied EOP directly. Velocity includes LOD-adjusted spin
and omits pole rates. In the same sample the peak modeled celestial pole rate corresponds
to 0.055 mm/s at 7,000 km. The caller supplies polar motion at the instant, so observed
polar-motion derivatives are unavailable. Subdaily tides and libration are outside the model.

Coefficient rows in `priv/earth_orientation` are compiled offline. To regenerate from a local
ERFA v2.0.1 checkout, run `python3 dev/extract_earth_orientation.py /path/to/erfa/src`.
The extractor checks the source hashes. The ERFA notice accompanies the rows. Run
`mix run dev/earth_orientation_bench.exs` in this package to repeat the accuracy sweep and timings.
[ERFA v2.0.1](https://github.com/liberfa/erfa/tree/v2.0.1), [SOFA Earth attitude cookbook](https://www.iausofa.org/cookbooks).

## Workspace dependencies

`orbital_assurance`, `orbital_foundation`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.Astro.ArtifactCatalog`, the contract modules this package owns.
- Provides `:model_validation_providers`: `Orbital.Astro.Propagators.ValidationRecords`.
- Consumes `:propagator_backends`: backend descriptors (`name`, `module`, `validation_id`, ...) read by `Orbital.Astro.Propagators.Registry`.

## Tests

```sh
tools/gate orbital_astro
cd packages/orbital_astro && mix test
```
