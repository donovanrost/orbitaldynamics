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

## SGP4 mean elements

`Orbital.OrbitData.Tle.decode/1` reads one two- or three-line record.
`Tle.decode_many/1` returns a result per record. For a large catalog, pass
`File.stream!(path)` to `Tle.stream/1` and consume results as they arrive.
When all records must be retained, running eager decoding in a separate worker
with a larger minimum heap can reduce garbage collection.
A successful record carries its source lines, diagnostics and typed
`Sgp4Elements`. Errors identify the physical line and inclusive byte columns.
The default reader verifies checksums. Use `checksum: :record` to retain
checksum failures and `trailing: :keep` for Vallado's appended run parameters.

`Sgp4Elements.from_omm/2` reads the same type from a decoded CCSDS OMM and a
zero-based segment index. Both readers use TEME of date, UTC, degrees, and
published Kozai mean motion in revolutions per day. TLE Alpha-5 and numeric OMM
catalog IDs resolve to integers. TLE epoch years span 1957–2056, with day zero
denoting December 31 of the previous year. The library's Earth frame tree
provides the TEME transformations.
