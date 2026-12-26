# orbital_orbit_data

Namespace `Orbital.OrbitData`.

The orbit-data adapter boundary: accepted planning-state artifacts, TLE/OMM interchange, OEM import and metadata, covariance rules and trust boundaries, spacecraft state estimates and maneuver-execution deltas.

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
tools/test orbital_orbit_data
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

### Writing mean elements

```elixir
alias Orbital.OrbitData.{Catalog, Sgp4Elements, Tle}
alias Orbital.Ccsds.{Header, Omm}

{:ok, %{elements: elements}} = Tle.decode(input)
{:ok, lines} = Tle.encode(elements, catalog_number: :alpha5)

header = %Header{creation_date: "2026-01-01T00:00:00Z", originator: "EXAMPLE"}
{:ok, message} = Sgp4Elements.to_omm(elements, header: header)
{:ok, xml} = Omm.encode(message, format: :xml)
{:ok, kvn} = Omm.encode(message)

{:ok, report} = Catalog.write_omm(snapshot, File.stream!("out.xml"), header: header, format: :xml)
{:ok, report} = Catalog.write_tle(snapshot, File.stream!("out.tle"), on_row_error: :skip)
```

Both writers require Earth TEME of date and a UTC epoch. Errors return
`{:error, %Orbital.OrbitData.EncodeError{}}` with field, reason, input value and
either an OMM keyword or a TLE line and inclusive byte columns. Name lines use
line zero. A TLE carries the two published Taylor coefficients unchanged.
The [column conventions](https://celestrak.org/columns/v04n03/) use two
69-byte lines, each ending in a checksum digit followed by LF. Digits
contribute their value and minus signs contribute one, modulo ten.

All TLE rounding is nearest, ties to even, on the exact input value. A
floating-point literal can lie on either side of a decimal midpoint. The
writer checks domain limits and rejects overflow after rounding.

| Field | Canonical output and limits |
|---|---|
| Catalog | Five digits through 99999. Opt in to [Alpha-5](https://www.space-track.org/documentation) through 339999 with `catalog_number: :alpha5`. I and O are skipped. |
| Classification and ephemeris | U, C or S and type 0 or 2. |
| International designator | `YYYY-NNNPPP` with 1957–2056, 000–999 and one to three uppercase letters. A missing designator gives eight spaces. |
| Epoch | 1957–2056 both before and after rounding. One tick is 864 µs. Day numbers start at 001 and carry across year boundaries. |
| First coefficient | Signed implied zero and eight fractional places. Rounded magnitude must be below one. |
| Second coefficient and B* | Five implied decimal places, signed exponent −9 through +9. The smallest step is 10⁻¹⁴, including gradual underflow to zero. Mantissa carry advances the exponent. Zero is ` 00000+0`. |
| Angles | Four fractional places in degrees. Inclination spans 0–180, other angles 0–360 inclusive. No wrapping. |
| Eccentricity | Seven implied fractional places, nonnegative and below one. |
| Mean motion | Eight fractional places, strictly between 0 and 100 rev/day. |
| Set and revolution | Space-padded integers 0–9999 and 0–99999. A missing set stays blank. Neither counter wraps. |

Missing revolution or derivative values fail by default. `missing: :zero`
explicitly fills them in TLE. A nil name omits the name line. Otherwise
`name_line: :plain` preserves trimmed printable ASCII names unless the reader
would interpret them as comments, prefixes or data. Use `:zero` to add a
`0 ` prefix or `:none` to discard the name. Optional `name_width: 24` pads
the name and rejects longer text. See the [corpus notes](test/fixtures/tle/README.md)
for normalization counts and provenance.

### OMM editions and precision

Supply a header with creation date and originator. Version 3.0 uses SGP4
and allows header classification and a message ID. Version 2.0 uses
SGP/SGP4 and excludes both optional header fields. Names and identifiers
use `UNKNOWN` for nil on the wire. Typed reads restore nil, including in GP
catalogs. A literal `"UNKNOWN"` in either typed field is reserved and fails
on export. Text must be nonempty printable ASCII, without edge spaces, and
fit the 254-byte KVN line profile. Catalog numbers are numeric up to nine
digits. The set number is limited to 0–9999. Revolution numbers are nonnegative.

The pinned SANA 2.0.0 master requires set and revolution numbers. Masters
3.0.0 and 4.0.0 specify OMM 3.0 and allow their omission. All three require
the first derivative and the paired drag and second derivative fields for
SGP4. Typed export enforces these constraints for both formats.
`missing: :zero` can fill absent derivatives only. For OMM 3.0, use
`Sgp4XpElements.from_omm/2` and `Sgp4XpElements.to_omm/2` to exchange
SGP4-XP type 4 with BTERM and AGOM in m²/kg. XP is excluded from TLE,
catalog ingestion and propagation.

Epoch fractions use six through fifteen digits, preserving femtoseconds.
XML preserves binary64 values. [CCSDS 502.0-B-3](https://ccsds.org/Pubs/502x0b3e1.pdf)
§§7.5.6–7 limit KVN mantissas to 16 digits. TLE values survive both
encodings exactly. For values needing more digits, KVN rounds to 16 digits
and guards the largest finite double against overflow. Across all binary64 decimal
decades, half a 16-digit decimal step is less than 4.5 units in the last
place (ulps) at the smallest spacing in that decade. Re-reading therefore
moves at most four binary64 steps, a bound attained in the tests. Use XML for
exact exchange of arbitrary doubles. The
[offline validator](../orbital_ccsds/dev/tdm_schemas/validate.py) accepts
`--offline --cache DIR --master-version 4.0.0 FILE.xml` with the pinned schemas.

### Streaming catalog output

`Tle.encode_many/3` accepts an enumerable of elements. The two catalog
writers read packed rows in snapshot order, including sparse integer
overrides, and emit chunks of up to 512 records to a collectable. KVN is
a sequence of messages for `Omm.decode_all/1`. XML is one nonempty NDM
collection. Every member uses the supplied header, which must omit the
per-message ID. State and ephemeris rows produce errors.

The default `on_row_error: :halt` stops at the first failure. A file may
already contain complete chunks and an unfinished XML document. Use a
temporary file for atomic replacement. With `:skip`, the report includes
ordered `{row, id, error}` triples. Rows are zero-based and IDs are catalog
primary keys or the input catalog number for `Tle.encode_many/3`. All-skipped
XML fails with `:empty_collection`. Successful reports include `rows_written`,
`skipped` and the collectable's final `output`. Memory is bounded for a file
sink plus storage for each skip. A list sink retains all chunks.

## Space-object catalogs

`Orbital.OrbitData.Catalog` accepts caller-supplied snapshot bytes. Each member
has a unique relative name, a format (`:tle`, `:omm`, `:gp_json`, `:opm` or `:oem`), and an identity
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
Each duplicate primary has one error with an `occurrences` list of all
member names and zero-based records, in source order. Groups follow other
errors in order of first occurrence. Even in exclusion mode, duplicates
invalidate the snapshot. On failure, accepted counts, epoch range and alias
collisions include all otherwise valid rows. Only rejected input records
or members contribute to the exclusion count.

Snapshots store mean elements, TAI epochs, strings and hash indices in
shared binaries. Use `Catalog.size/1` for the row count, `Catalog.row/2`
for a primary lookup and `Catalog.entry/2` for a zero-based row. The
snapshot implements `Enumerable`, including slicing. Use `Catalog.fetch/2`
or enumeration when you need complete entries, for example to inspect
provenance or evaluate covariance. Each access constructs a typed entry.
For bulk operations, use `Catalog.ids/1` for screening identifiers,
`Catalog.assess/3` for staleness and `Catalog.elements/1` for
[direct batch propagation](../orbital_sgp4/README.md#propagating-a-packed-catalog).
These operations skip full entry reconstruction.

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

### Cross-provider identity links

Use `Catalog.Links` to attach caller assertions to an immutable snapshot for one epoch
or inclusive screening window. No link is inferred from an orbit, name or shared
designator. Primary IDs and snapshot row numbers stay unchanged.

Each named member contains UTF-8 JSON Lines. Supply one object per line with two
qualified IDs and nonblank provenance. The assertion date is an ISO calendar date.
Validity bounds are inclusive UTC timestamps ending in Z, resolved to split TAI
seconds and femtoseconds using the bundled leap table. Omitted or null bounds are
open. Omit `valid` for a timeless assertion.

```json
{"ids":[{"namespace":"OWNER","value":"00017"},{"namespace":"SATCAT","value":100000}],"asserted_by":"analyst","source":"registry export","asserted_on":"2024-01-01","valid":{"from":"2024-01-01T00:00:00Z"}}
```

```elixir
alias Orbital.OrbitData.Catalog.Links

files = [{"identities.jsonl", bytes}]
opts = [
  source: "caller archive",
  window: {hd(epochs), List.last(epochs)},
  primary: {"OWNER", "00017"},
  policy: %{"exclude_primary" => true, "representatives" => ["PRECISE", "SATCAT"]}
]
{:ok, links} = Links.build(snapshot, files, opts)
{:ok, replayed} = Links.replay(snapshot, files, opts, links.lock)
{:ok, selected} = Links.screening(replayed, epochs)
```

Members are ordered by name. Blank lines, duplicate keys, unknown fields and malformed
records fail the build. An optional final newline is valid. With `on_record_error: :exclude`,
inspect `links.report["errors"]` before using a partial result. Each error identifies
the member, one-based line, zero-based record and field. `Links.link(links, i)` expands
the zero-based accepted assertion, its original provenance, endpoint locations,
activity and cycle flag. `Links.findings/1` streams affected assertions in source order.
`links.report["counts"]` counts activity and endpoint issues
per assertion and conflicts and ambiguities per component.

* Only claims covering the entire window join rows. Partial overlap prevents
  suppression in all touched components. Disjoint claims are inactive.
* Resolution checks exact primaries and COSPAR aliases together. Dangling endpoints
  never bridge rows. A multi-match quarantines the claim and makes all candidates
  and the opposite endpoint unsafe during overlap. A declared primary may be
  entirely external or a unique primary row. Alias-only and ambiguous subjects fail.
* Links are undirected. A repeated namespace in a component is conflicting, even
  across a chain. Direct fan-out to distinct rows of one namespace is also ambiguous.
  A cycle-closing edge, including a self-link or reverse assertion, is informational.
  `Links.component(links, row)` returns located members, safety reasons and link indices.
* The default policy keeps all rows. `exclude_primary` removes the safe subject
  component. For unsafe components only the exact subject row can be removed.
  `representatives` retains the first ranked namespace present in each safe group.
  Ties, unsafe groups and groups without a ranked row retain all secondaries.
  Inspect `Links.rows/1` and `Links.exclusions/1` for ordered rows and exclusion reasons.

Keep the `space_object_crosswalk` lock alongside the catalog lock. It binds member
bytes, catalog reference and interpretation, exact window, primary, policy, report
and ordered row digest. Rebuild for a new window. `Links.screening/2` rejects epochs
outside the bound window and returns `{:error, :empty_selection}` when nothing remains.
Use the returned packed elements, namespaced string IDs and selection together.
`Catalog.Elements.select/2` also gathers arbitrary strictly increasing row lists
and rebases sparse OEM indices.

Run `mix run dev/links_bench.exs 100000 500000` in this package. On an eight-scheduler
OTP 29 runtime, median builds over three runs took 0.32 s and 1.67 s for 50k and
250k disjoint claims respectively. With one claim per row, half dangling, 1% bounded
and injected conflicts and cycles, the medians were 0.72 s and 3.84 s. The overlay
including raw inputs retained about 57 MB and 104 MB respectively at 500k rows.
Ordinary ingest builds no overlay. Separate 500k-row ingest medians were 4.11 s
before and 4.12 s after the change.

### OEM catalog entries

Each KVN or XML OEM contributes one object. Use a namespace with the file's
OBJECT_ID or supply a primary key. All segments must agree on object name,
identifier, Earth centre and time system. The catalog keeps the decoder's
packed histories and a split TAI index. The report records the resolved
method, degree, frame and usable interval for each segment in source order.
Replay checks these choices along with the declaration and original bytes.

```elixir
member = {"owner.oem", bytes, %{format: :oem, namespace: "OWNER",
                                options: [default: {:hermite, 3}]}}
{:ok, s} = Catalog.ingest([member], source: "caller archive")
%{orbit: {:ephemeris, e}} = Catalog.entry(s, 0)
{:ok, state} = Orbital.OrbitData.Ephemeris.evaluate(e, query_epoch)
```

The scalar state uses the segment frame (EME2000/J2000, GCRF, TEME or
generic ITRF) and the query epoch. UTC, TAI, TT and GPS labels map to TAI
before interpolation, including UTC leap-second samples. Use a TAI query
for an instant inside an inserted second. Each USEABLE bound defaults to
the corresponding START_TIME or STOP_TIME and must be bracketed by samples.
Both ends are inclusive. At a shared endpoint, `Ephemeris.evaluate(e, epoch, :left)`
returns the earlier segment's limiting state. The default (`:right`) returns
the later state. Elsewhere both sides agree, including at a lone segment start.
`Catalog.covariance/3` selects the later segment at a shared endpoint even
when the closest approach occurs on the earlier piece at that instant.
Padding samples can support interpolation. No cadence is inferred within a
segment. A query in a gap or beyond coverage returns
`{:error, {:outside_coverage, tai_epoch}}`. No window crosses a segment.

Both interpolation keywords must appear together. Only their joint absence
allows the optional member default. Missing bindings, insufficient nodes,
unordered samples and unsupported methods or degrees reject the member.
The degree is polynomial degree, following the
[NAIF interpretation](https://naif.jpl.nasa.gov/pub/naif/utilities/PC_Windows_64bit/oem2spk.ug).
This differs from Orekit's degree-plus-one sample count for Hermite.

| Binding | Nodes | Velocity |
| --- | ---: | --- |
| `:hermite`, odd degree 3–15 | (degree + 1) / 2 | derivative of the position polynomial |
| `:lagrange`, degree 1–15 | degree + 1 | independent polynomial through supplied velocities |
| `:linear`, degree 1 | 2 | linear interpolation of supplied velocities |

Exact epochs return the source PV. Otherwise the bracket centres a consecutive
window, with any extra node on the later side. Shift the window inward at either
data end. Acceleration columns are preserved and unused. These rules implement
a bounded profile of [CCSDS 502.0-B-3, section 5](https://ccsds.org/Pubs/502x0b3e1.pdf).
On a circular 7000 km two-body orbit sampled every 60 s, maximum position
errors at the first 1440 interval midpoints were 0.319 m, 0.100 mm and
0.055 micrometres for Hermite 3/5/7, and 10.5 mm, 0.028 mm and 0.082
micrometres for Lagrange 5/7/9. Reproduce with
`mix run dev/oem_scalar.exs` in orbital_sgp4. These are synthetic checks,
not bounds on other trajectories or irregular windows.

For OEM entries, `Catalog.Entry.epoch/1` is the UTC CREATION_DATE converted
to TAI. Signed age measures message age only. It says nothing about the
observation or orbit-fit epoch. The separate `catalog.ephemeris_age` limit
uses the same days and action fields as `catalog.element_age`. An assessment
with OEM rows includes `age_ranges_days` by kind and `coverage_gaps` by ID.
Any uncovered part of the requested span forces `:fail`, even with no age limit.

The digested covariance policy includes `"ephemeris" => %{"rule" => "nearest"}`
by default. Add a nonnegative `"max_offset_s"` inside that map to limit
absolute separation. The closest block in the query segment wins, later on a
tie. Its matrix remains at the source epoch (original label and TAI instant)
in its declared axes, defaulting to the segment frame. RTN, RIC, RSW,
RSW_INERTIAL and RSW_ROTATING labels are retained without conversion.
`offset_s` is query minus block time. No covariance is propagated or blended.
The symmetric matrix reconstructed from the triangle must pass the normalized
principal-minor check at relative tolerance 1e-12. A distant block returns
`{:unavailable, :covariance_too_distant}`. Only a segment without blocks
uses the policy fallback. Calibrated GP rules cannot supply an OEM matrix.

### Calibrated GP covariance

Pass `%{"model" => "calibrated_rules", "rules" => "gp_rtn_rms.v2"}` to `Catalog.CovariancePolicy.parse/1`. The low polar cell combines the squared RTN position RMS of GRACE-1 and TerraSAR-X with equal weight per satellite, then takes the square root. It uses the published signed daily bins from −7 to +7 days. Zero is assigned to the first forward day. RMS includes bias and serves as the component sigma for a diagonal zero-mean Gaussian assumption. The source comparisons cover low solar activity in 2007–2009. Atmospheric drag, maneuvers, bias, correlations and non-Gaussian tails limit transfer to individual objects. [Aida et al., Tables 1 and 6](https://elib.dlr.de/74502/1/2009_ISSFD_Paper_AIDA.pdf)

The two reference altitudes were 450 and 514 km, eccentricities 0.0013 and 0.0012, and inclinations 89° and 97.4°. The declared envelope allows both apsides from 435 to 530 km, eccentricities through 0.002, and inclinations from 88.5° to 98°. Classification recovers the Brouwer mean semimajor axis from the catalog Kozai mean motion using the SGP4 initialization equations and WGS-72 gravity (398600.8 km³/s², equatorial radius 6378.135 km, J₂ 0.001082616). The evidence includes both apsidal altitudes. Age uses elapsed TAI. Missing calibration, out-of-range ages and Cartesian state inputs return explicit `{:unsupported, reason}` results.

**Navigation coverage is replay only.** With query time minus element epoch in days, the BeiDou-3 MEO envelope supports [−7, −6) and the station-kept BeiDou GEO envelope supports [−7, −5). Other navigation ages, GPS, Galileo and GLONASS did not clear verification and stability checks. The envelopes describe the orbits of the measured satellites. The lookup does not check object type or distinguish supplemental fits. For GEO, both apsides must be 35,668–35,905 km above the reference radius, inclination 0.7–2.2° and eccentricity at most 0.0027. This admits other inclined station-kept satellites and slow drifters within roughly 118 km of synchronous altitude, even though they were outside the measured population. See the [calibration study](../orbital_sgp4/dev/calibration/README.md) for the measured populations, uncertainty, solar conditions and limitations.

A caller may pass a rule map in place of the bundled name. Use [the v2 declaration](../orbital_astro/priv/gp_rtn_rms.json) as the schema. Each cell identifies its source, coverage and inclusive element envelope. Ordered, distinct nonzero integer `day` bins carry positive `sigma_rtn_km` triples. Missing days decline without interpolation. New measurements carry `ci95_rtn_km` (three lower/upper pairs), `n_satellites`, `n_element_sets` and `n_samples` together. Published polar values lack this group. Screening evidence includes these fields when available, rule identity and digest, cell, day, sigmas, square-kilometre matrix and both epochs.

### Precise orbit positions

`Orbital.OrbitData.SP3.parse/1` reads uncompressed position-only SP3-c/d bytes on a regular grid. It returns exact epochs, a satellite list, frame and agency labels, and positions in km with manoeuvre, prediction and missing-clock indicators. All-zero positions become `nil`. It rejects velocity products, unknown time systems and inconsistent record order. The caller supplies the data and interprets the terrestrial frame. No network access is involved.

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

### Catalog export throughput

Run the [writer benchmark](dev/writer_bench.exs) from this package with
`ERL_FLAGS='+S 1' mix run dev/writer_bench.exs 500000 --baseline`, then
`mix run dev/writer_bench.exs 500000`. The input uses verification elements
with synthetic identifiers. The writer streams 500,000 rows to a local
file in order, on one process. Each timing is the median of five runs after
warm-up on arm64, Elixir 1.20.4 and OTP 29. The eight-scheduler VM uses the
same serial writer. Each pair below gives one scheduler then eight.

| Format | µs/row | Rows/s | Sampled peak RSS growth (MiB) | Heap bytes/row |
|---|---:|---:|---:|---:|
| TLE | 3.31 / 3.09 | 302,538 / 323,954 | 0.58 / 0.52 | 2,163 |
| OMM KVN | 7.25 / 6.45 | 137,874 / 154,952 | 0 / 3.52 | 7,365 |
| OMM XML | 7.34 / 6.56 | 136,259 / 152,354 | 1.52 / 3.00 | 7,640 |

RSS is sampled with `ps` about every 50 ms above the resident snapshot
before each format, including warm-up. Zero means no observed increase.
Allocator reuse and sampling can conceal short peaks. Heap allocations
come from a separate 10,000-row `:tprof` call-memory sample with a list
sink, at eight bytes per word, excluding off-heap binary payloads.
Reconstructing typed entries and encoding 100,000 rows in 512-record groups
took 3.76, 54.01 and 59.27 µs/row respectively with one scheduler.
The XML baseline writes one collection per group.

TLE exceeded the provisional 2 µs/row target. On 10,000 rows the original
checksum took 31% of traced time. Consuming four bytes per step reduced
median write time from 5.45 to 4.74 µs/row and read time from 5.95 to
5.40 µs/row. Direct fixed-width digit emission then reduced writes from
4.71 to 3.07 µs/row in a separate paired trial. The final profile attributed
16% to checksums and 12% to row assembly, with no exact-ratio fallbacks on
the TLE grid.

### Catalog throughput

The [catalog benchmark](dev/catalog_bench.exs) generates TLE members in memory
from verification cases, with unique primary identifiers and aliases. The
[GP benchmark](dev/gp_bench.exs) cycles three verification cases. These
measurements used OTP 29 on arm64 with two schedulers and the default heap.
Pairs give the former tuple and map snapshot followed by the packed snapshot.
Timings use a warm-up and five samples. Peak RSS is a separate single build
in a fresh VM including feed generation. MB uses decimal units.

| Input | Receiver B/row | Flat storage B/row | Send µs | Peak RSS MB | Ingest µs/row |
| --- | ---: | ---: | ---: | ---: | ---: |
| TLE 10k | 1393 → 185 | 1548 → 0.1232 | 3923 → 2 | 151 → 110 | 12.31 → 6.28 |
| TLE 100k | 1490 → 184 | 1548 → 0.0132 | 77664 → 3 | 634 → 216 | 22.56 → 8.3 |
| TLE 500k | 1537 → 184 | 1547 → 0.0033 | 358062 → 5 | 3040 → 607 | 28.2 → 8.11 |
| GP JSON 10k | 1152 → 188 | 1434 → 0.1232 | 3537 → 2 | 150 → 111 | 24.53 → 19.3 |

Receiver bytes include the post-GC process heap and all unique referenced
binaries. Flat storage uses `:erts_debug.flat_size/1` on rows and indices,
excluding the report, lock and dataset. The binary payload is shared.
For GP rows the copied storage overhead is constant for a fixed member table.
State vectors, supplied covariance, overflow fields, warnings and collision
reports can increase the copied term. Send measures a fresh receiver’s
acknowledgement before collection.

| Input | Primary index ms | Primary row ns | Primary fetch ns | Alias rows ns | Alias fetch ns |
| --- | ---: | ---: | ---: | ---: | ---: |
| TLE 10k | 2.49 → 1.45 | 125/209 → 208/417 | 166/250 → 417/1458 | 125/167 → 208/458 | 125/250 → 458/1500 |
| TLE 100k | 32.92 → 17.33 | 333/750 → 291/583 | 167/333 → 666/1750 | 458/875 → 250/542 | 292/542 → 625/1666 |
| TLE 500k | 220.9 → 112.02 | 500/916 → 416/750 | 292/459 → 750/1875 | 667/1042 → 417/2875 | 500/708 → 792/1917 |
| GP JSON 10k | 2.47 → 1.45 | 125/167 → 167/458 | 125/167 → 417/1334 | 125/167 → 208/416 | 125/209 → 458/1541 |

Lookups show p50/p99 over 10,000 deterministic probes per column. Index
construction starts with prepared keys and includes duplicate detection.
At 500k rows a bulk map took 75.8 ms before locating any duplicates, but
still required copying the map between processes. Binary search on the same
sorted hash and row pairs took 792/2,000 ns per probe. The packed bucket
directory bounds the initial search to a contiguous run and exact identifier
comparisons resolve hash collisions.

| Input | Full iteration ms | Age assessment µs |
| --- | ---: | ---: |
| TLE 10k | 0.113 → 3.076 | 912 → 0.2238 |
| TLE 100k | 1.097 → 26.813 | 8996 → 0.2291 |
| TLE 500k | 5.511 → 129.582 | 44833 → 0.2429 |
| GP JSON 10k | 0.114 → 3.261 | 931 → 0.2237 |

Full iteration sums record numbers while visiting complete entries. Reading
an existing tuple element was cheaper than rebuilding an entry with nested
epochs, strings and mean elements. Use the column operations above when only
one field or a propagation grid is needed. Age assessment uses one
reference time and no exceedances. The packed snapshot retains exact TAI
extrema. Only a threshold violation requires scanning the TAI column to
identify the affected rows. Packed assessment times average 10,000 calls
per sample to resolve sub-microsecond intervals.

```sh
ERL_FLAGS='+S 2' mix run dev/catalog_bench.exs 10000 100000 500000
mix run dev/gp_bench.exs verify 30000
ERL_FLAGS='+S 2' mix run dev/gp_bench.exs kvn 30000 default
```

The GP benchmark accepts `tle`, `json`, `kvn` or `xml` and `default` or
`sized`. It reports format, count, heap, optional plain JSON decode time,
decode time and ingest time in microseconds per object. For parser cost
alone, an earlier 30k run with the same scheduler and heap settings measured
19.02 µs for GP JSON, 54.12 µs for KVN and 114.74 µs for XML per object.

`CovarianceEphemeris.seed/4` binds a decoded OPM or OEM covariance block to its segment
metadata and matching state. Supply `acceleration:` for rotating RTN/RIC inputs.
`CovarianceEphemeris.oem/3` builds a multi-epoch OEM from a propagated arc, with the
six-dimensional Cartesian marginal in each block. Local output selects
`covariance_frame: {:rtn, :inertial | :rotating}`. A rotating export takes a chief
acceleration callback. Feed the resulting message to `Orbital.Ccsds.Oem.encode/2`
for XML or KVN. [CCSDS ODM Annex B5](https://ccsds.org/Pubs/502x0b3e1.pdf), [SANA orbit-relative frames](https://sanaregistry.org/r/orbit_relative_reference_frames/)
