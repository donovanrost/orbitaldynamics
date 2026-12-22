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

## Space-object catalogs

`Orbital.OrbitData.Catalog` accepts caller-supplied snapshot bytes. Each member
has a unique relative name, a format (`:tle`, `:omm`, `:gp_json` or `:opm`), and an identity
declaration. TLE and SGP4 OMM produce TEME mean elements. OPM produces an
Earth-centred Cartesian state with its declared frame and epoch.

```elixir
alias Orbital.OrbitData.Catalog

members = [
  {"gp.omm", omm_bytes, %{format: :omm, namespace: "SATCAT"}},
  {"state.opm", opm_bytes, %{format: :opm, primary: {"PROVIDER", "00017"}}}
]

{:ok, snapshot} = Catalog.ingest(members, source: "caller archive", version: "release-1")
{:ok, entry} = Catalog.fetch(snapshot, {"PROVIDER", "00017"})
{:ok, days} = Catalog.age_days(entry, analysis_epoch)
{:ok, replayed} = Catalog.replay(members, [source: "caller archive"], snapshot.lock)
```

SATCAT keys are integers, COSPAR keys are international designators, and provider
keys are opaque strings. GP catalog numbers have already been decoded as numbers.
For a single-object CCSDS file, an explicit primary can preserve a provider key's
leading zeros. Duplicate primary keys invalidate a snapshot. `Catalog.by_alias/2`
returns all entries asserting an alias in member-name and record order.

The report includes zero-based record locations, member declarations, epochs,
counts and alias collisions. Invalid input fails the import by default.
`on_record_error: :exclude` returns a partial catalog with diagnostics for each
omission. Inspect member-level errors separately: a failed document can contain
an unknown number of objects. TLE members accept the existing checksum and
trailing-column reader policies under `options`. Replay binds the effective
options, identities, exact bytes and report. The caller may supply a
`DateTime` as `retrieved_at` for provenance.

Use `Catalog.assess/3` with a reference epoch or ordered pair of epochs and a
parsed reference-data policy. The optional `catalog.element_age` rule compares
the maximum absolute age in days to the limit. Signed ages use elapsed TAI.
Positive age means the element epoch precedes the reference.

`Catalog.CovariancePolicy.parse/1` accepts
`%{"model" => "require_supplied"}` or a declared
`%{"model" => "constant_rtn_position_sigma", "model_id" => id, "units" => "km", "sigma_rtn" => [r, t, n]}`.
Record its declaration and digest with the assessment. `Catalog.covariance/3`
returns supplied Cartesian covariance at its source epoch when present. For a
missing matrix the declared sigma model supplies a position-only diagonal in the
object's radial, transverse and normal axes at the query epoch. Its sigmas stay
constant with propagation age. The caller owns their calibration.

### Calibrated GP covariance

Pass `%{"model" => "calibrated_rules", "rules" => "gp_rtn_rms.v1"}` to `Catalog.CovariancePolicy.parse/1`. The bundled rule combines the squared RTN position RMS of GRACE-1 and TerraSAR-X with equal weight per satellite, then takes the square root. It uses the published signed daily bins from −7 to +7 days. Zero is assigned to the first forward day. RMS includes bias and serves as the component sigma for a diagonal zero-mean Gaussian assumption. The source comparisons cover low solar activity in 2007–2009. Atmospheric drag, maneuvers, bias, correlations and non-Gaussian tails limit transfer to individual objects. [Aida et al., Tables 1 and 6](https://elib.dlr.de/74502/1/2009_ISSFD_Paper_AIDA.pdf)

The two reference altitudes were 450 and 514 km, eccentricities 0.0013 and 0.0012, and inclinations 89° and 97.4°. The declared envelope allows both apsides from 435 to 530 km, eccentricities through 0.002, and inclinations from 88.5° to 98°. Classification recovers the Brouwer mean semimajor axis from the catalog Kozai mean motion using the SGP4 initialization equations and WGS-72 gravity (398600.8 km³/s², equatorial radius 6378.135 km, J₂ 0.001082616). The evidence includes both apsidal altitudes. Age uses elapsed TAI. Missing calibration, out-of-range ages and Cartesian state inputs return explicit `{:unsupported, reason}` results.

A caller may pass a rule map in place of the bundled name. Use `Orbital.Astro.AssumedCovariance.bundled().declaration` for the schema. Cells identify their source, coverage, inclusive element envelope, and ordered signed propagation days with positive RMS in km. The model returns the rule identity and digest, cell, bin, sigmas, square-kilometre matrix and both epochs for screening. MEO, GEO and highly eccentric orbits need additional independent age-resolved RTN data. Kelso's GPS comparisons show per-satellite figures and Flohrer's external comparisons aggregate ages. [Bundled rule](../orbital_astro/priv/gp_rtn_rms.json)

`Catalog.bundled/0` loads three entirely synthetic offline records from
`priv/catalog` and verifies their checksums. They illustrate the formats,
namespaces and covariance policy. The values have no operational provenance.

### GP catalogs

Pass a complete feed as a single member. Choose one of these declarations for
the bytes supplied by the caller.

```elixir
json = %{format: :gp_json, namespace: "SATCAT"}
omm = %{format: :omm, namespace: "SATCAT", options: [profile: :gp_producer]}
{:ok, catalog} = Catalog.ingest([{"gp.json", json_bytes, json}], source: "archive")
{:ok, %{orbit: {:sgp4, elements}}} = Catalog.fetch(catalog, {"SATCAT", 25544})
```

An `:omm` member accepts KVN, including concatenated records, or XML, including
an NDM collection. Omit `options` for strict reading. The same profile works
with `Orbital.OrbitData.inspect_ccsds_omm/2` for one message. The
[typed JSON declaration](../orbital_ccsds/README.md#typed-gp-json) accepts
CelesTrak-style arrays and takes no options.

The three encodings yield the same `:omm` entries, mean elements, primary
index and aliases for equivalent data with the same member name and record order.
A free-text object ID outside the COSPAR grammar produces a warning and stays
in the elements. Missing IDs produce no alias. Use `Catalog.Entry.epoch(entry)`
for the source epoch.

Each GP member report records message count and aggregates deviations by
kind and keyword with a count, first zero-based record and first source line
(JSON has no line). JSON reports also list implied metadata. Replay binds
these details, the declared format and profile, and the exact input bytes.
Malformed JSON or XML invalidates that member, even if parsing reached valid
records first. KVN and JSON record errors support exclusion by index.

### Catalog throughput

The [GP benchmark](dev/gp_bench.exs) cycles three Vallado cases with synthetic
identifiers. Times below are median microseconds per object for 30,000 objects
on an Apple M1 Pro, OTP 29, two schedulers, after warm-up. Each cell gives
decode / full ingest. The two measurements run independently. Decode returns
all OMM results, while ingest folds each record into the snapshot. The TLE
reference consumes a stream of verification records with rewritten IDs.

| Format | Default heap | Minimum 600 words per object |
| --- | ---: | ---: |
| TLE | 3.07 / 15.62 | 3.29 / 5.77 |
| GP JSON | 19.02 / 26.80 | 10.50 / 16.02 |
| GP KVN | 54.12 / 59.42 | 26.26 / 33.02 |
| GP XML | 114.74 / 104.81 | 47.59 / 53.03 |

The benchmark runs five samples per stage, three for XML. The XML VM peaked
at 476 MiB by default and 1,950 MiB pre-sized. A large minimum heap trades
memory for fewer collections.
The KVN process peaked at 482 MiB by default and 1,887 MiB pre-sized across
all stages. In separate default-heap runs, generating the 18.2 MiB feed alone
peaked at 150 MiB. The decoded messages occupied 78.4 MiB as flat terms and
the final snapshot 38.7 MiB. Process peaks include temporary allocations and
the VM.

KVN ingestion took 3.8 times the TLE time by default and 5.7 times with a
pre-sized heap. In a separate pre-sized run, tokenizing and trimming the
24 assignments took 10.0 µs per object and building the typed fields took
9.8 µs. TLE reads fixed columns directly.

```sh
mix run dev/gp_bench.exs verify 30000
ERL_FLAGS='+S 2:2' /usr/bin/time -l mix run dev/gp_bench.exs kvn 30000 default
```

Use `tle`, `json`, `kvn` or `xml` and `default` or `sized`. The output tuple gives
format, count, heap, plain JSON decode time if applicable, decode time and
ingest time in microseconds per object.

On the [50,000-object benchmark workload](../orbital_orbit_data/dev/catalog_bench.exs)
on an Apple M1, a dedicated build process with a pre-sized heap took 7.3 µs per
entry versus 20.8 µs with its default heap. When passing a snapshot between
processes, budget for copying the term. Its measured flat size was 1.47 kB per
entry, including repeated values and literals.

`CovarianceEphemeris.seed/4` binds a decoded OPM or OEM covariance block to its segment
metadata and matching state. Supply `acceleration:` for rotating RTN/RIC inputs.
`CovarianceEphemeris.oem/3` builds a multi-epoch OEM from a propagated arc, with the
six-dimensional Cartesian marginal in each block. Local output selects
`covariance_frame: {:rtn, :inertial | :rotating}`. A rotating export takes a chief
acceleration callback. Feed the resulting message to `Orbital.Ccsds.Oem.encode/2`
for XML or KVN. [CCSDS ODM Annex B5](https://ccsds.org/Pubs/502x0b3e1.pdf), [SANA orbit-relative frames](https://sanaregistry.org/r/orbit_relative_reference_frames/)
