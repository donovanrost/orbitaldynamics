# orbital_orbit_data

Namespace `Orbital.OrbitData`.

The orbit-data adapter boundary: accepted planning-state artifacts, TLE/OMM/OEM import and metadata, covariance rules and trust boundaries, spacecraft state estimates and maneuver-execution deltas.

## Main modules

- `Orbital.OrbitData`
- `Orbital.OrbitData.AcceptedPlanningState`, `AcceptedStateContract`
- `Orbital.OrbitData.Covariance`, `CovarianceRules`, `TrustBoundary`
- `Orbital.OrbitData.TleMetadata`, `OmmMetadata`, `OemInterpolation`

## Workspace dependencies

`orbital_artifact`, `orbital_assurance`, `orbital_astro`, `orbital_ccsds`, `orbital_foundation`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:artifact_catalogs`: `Orbital.OrbitData.ArtifactCatalog`, the contract modules this package owns.
- Provides `:model_validation_providers`: `Orbital.OrbitData.ValidationRecords`.

## Tests

```sh
tools/gate orbital_orbit_data
cd packages/orbital_orbit_data && mix test
```

## CCSDS interchange

OPM and OEM planning imports and OMM metadata inspection accept KVN and XML through `orbital_ccsds`. Export accepts `format: :xml` or the default `:kvn`. The planning adapters still select one OEM segment and retain their covariance binding and interpolation policies. Input files must include the required CCSDS header and metadata. Migrate keyword-based OEM covariance blocks to the standard six numeric rows, and use `MAN_EPOCH_IGNITION` in OPM maneuvers. Format violations return `Orbital.Ccsds.ParseError`.
