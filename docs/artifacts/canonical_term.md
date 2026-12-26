# Portable artifact identities

Choose the input before choosing the encoder. Hash exact bytes for a file,
line, schema bundle member or other byte stream. Use **orbital.json.v1** for
JSON document content that must agree with a compact writer. Use
**orbital.term.v1** for typed inputs and structured identity preimages,
including maps with non-text keys. A digest is reproducible from its specified
inputs. A summary may omit some of those inputs. Neither digest authenticates
the producer.

## Compact JSON profile

`Encoding.canonical_json/1` emits UTF-8 without normalization, indentation,
spaces between tokens, a BOM or a trailing newline. `Encoding.content_digest/1`
is lowercase SHA-256 of exactly those bytes. Sort object keys by unsigned
UTF-8 bytes. Elixir callers may also supply atom keys (their names) and
integer keys (decimal strings). The keys `nil`, `true` and `false` become
`"nil"`, `"true"` and `"false"`. Reject other keys and collisions after
conversion. Arrays retain order. Both `nil` and `:null` values become null.
Booleans stay booleans. Other atom values become strings, using the declared
artifact identifier for a module. Date, Time, NaiveDateTime and DateTime
values use their ISO 8601 strings. Other structs contribute their fields
without the struct tag. Use the typed profile when that tag matters.

Escape double quote and backslash with a backslash. Use the short escapes
for backspace, tab, LF, form feed and CR. Other controls below U+0020 use
`\u00XX` with uppercase hexadecimal. Leave slash, U+2028 and U+2029 literal.
Integers use exact decimal text. For finite binary64 use shortest round-trip
decimal digits, retaining a decimal point with at least one fractional digit.
Preserve `-0.0`. Scientific notation has one leading digit, lowercase `e`,
no plus sign and no exponent padding. Use it at absolute values at least
2^53. Below that threshold use the shorter form, preferring fixed on a tie.
For example, 100.0 stays fixed on a tie and 1000.0 becomes `1.0e3`. A reader that
merges integer and float tokens (including ordinary JavaScript JSON.parse)
cannot generally reproduce either profile. Preserve the tokens and large
integer precision.

The dataset lock, JSON evidence seals and local-search certificate use this
profile. Timeline revisions hash a streamed array in timeline, activity and
row ID order, sorting ties by encoded row. The independent mission verifier
checks the same vectors. Keep the NDM member format, feedback revision
framing, schema files and dataset manifest framing when checking those
domain contracts. A file digest includes any final newline. Checkpoint v2
uses typed fragments even for decoded JSON, as specified below.

## Typed identity derivations, version 1

Use the term digest below and retain each family's textual prefix where
present. Parentheses denote tuples and brackets denote lists. JSON object
keys and strings are binaries. When regenerating an artifact, also regenerate
its enclosing IDs, seals, handoffs and evidence. Old runtime-derived IDs
cannot be converted without their inputs.

| Family | Input to orbital.term.v1 |
|---|---|
| Authority context v2 | (contract, authority source, source revision, effective from, valid until, evaluation time), using canonical UTC strings |
| Downlink link budget | Artifact without id after key and scalar stringification, JSON null as nil |
| Resource state trace | JSON-safe artifact without id, with null as the atom null. Invalid rows bind (source activity, sorted reason codes), using 24 hex digits for a missing activity ID |
| Local search and hard eligibility | Normalized numeric parameter map, registry v2 without id, search root without id, or the declared content projection. JSON null is the atom null. The algorithm field is orbital.term.v1 |
| Campaign repair | (source plan ID, realized state without top-level model_limits, current epoch seconds, candidate source) |
| Campaign strategy v5 | [source plan ID, mission state snapshot, strategy policy, approval policy, branches] with recommendation eligibility appended when supplied. Drop model_limits from realized_state_snapshot.v3 recursively in snapshot and branches, then apply Encoding.encode_value (null as nil) |
| Execution policy | Normalized document without policy_fingerprint and executable_beam_digests. Policy comparisons use the normalized value's encoded bytes |
| Candidate refresh | First 16 hex digits of the ordered tuple in [BuildRefreshId](../../packages/orbital_campaign/lib/orbital/campaign/candidate_refresh/build_refresh_id.ex), including declared policy and excluding executable build pins |
| Feedback and objective disambiguators | First eight digits of (path, row) with index, type and subject where applicable. Contact rows use (path, index, row). Contention binds recommendation, contact, both indices and type. Timeline diffs bind timeline ID and both activity IDs, target IDs and contexts. These suffixes are scoped by the readable IDs and paths |
| Relay path | First 12 digits over [source, relay chain, station, downlink contact, latency, limit, products, collections] |
| Verified fleet | ReportData projection of activities, transitions, horizon and resources, with null as the atom null. Consumer conformance hashes its normalized semantic projections |
| Environment | Source-bound dataset fields without the verification ID, BLQ rows, gravity coefficient map, admittance (rows, columns, bytes), frequency (knots, stop), weather profile nodes or (slots, monthly nodes, file SHA-256). Derived data stays bound even when file bytes are unchanged |
| Ephemerides | (1, kernel SHA-256, target, observer, lower and upper times, axes, outputs, pieces) or (analytic model, grid, lower and upper times, outputs). OEM interpolation hashes the description without id and separately hashes source bytes |
| Maneuvers | Targeting problem with described forces. Station keeping binds (scenario, provenance, policy module, policy identity, config) and seals continuation data excluding measurement timing and the seal itself |
| Failed file verification | First 16 digits over (consumer, expected value) or (consumer, atom unsupported, unsupported kind) for nonportable input |

Authority provenance orders evidence by encoded bytes. A datetime carries
its fields as recursively typed evidence, including calendar, zone, offsets
and microsecond precision. A partial-byte bitstring carries its bit count and
base64 of the bytes padded with zero bits on the right. Replay checks padding.
The typed representation preserves even rejected inputs without decoding
external terms.

Fleet comparison tools use incremental term hashing for large reports. The
refined plan comparison hashes a list of (table name, rows) tuples in declared
table order, omitting work counts. The retained-batch probe hashes the ASCII
domain `retained_batches.v1`, a zero byte and consecutive encoded batches.
Run `python3 -IB packages/orbital_artifact/dev/identities.py` from the root to
check the [JSON vectors and artifact identities](../../packages/orbital_artifact/dev/identities.py).

## Runtime-only data

The [workspace gate](../../tools/orbital_workspace_tools/lib/orbital/workspace/identity_audit.ex)
checks the remaining uses against a counted list. Replay prefix, path and
job-local proof caches and orbit catalogue buckets stay VM-local. Screening
sort runs, opportunity partitions and verification rows are temporary storage.
Numerical propagation continuations bind opaque caller force configurations,
including callbacks. Resume them within the same installation and job. Their
bindings and cursor seals are transient and do not identify published output.
Worker byte accounting uses external sizes. Cache entries, spills and heap
sizes have no portable identity contract. The checkpoint payload is the
separate byte-storage exception described below. Build and executable pins
identify the installation itself.

## Typed digest


The `orbital.term.v1` digest is the lowercase hexadecimal SHA-256 of the ASCII
bytes `orbital.term.v1`, one zero byte, and exactly one encoded value.
[Deterministic external terms](https://www.erlang.org/doc/apps/erts/erlang.html#term_to_binary/2)
only promise consistent output within an OTP major release.
[Canonical JSON](https://www.rfc-editor.org/rfc/rfc8785.html#section-3.1) would
require extra conventions for large integers and typed map keys.

## Wire format

Each tag is one ASCII byte. Concatenate fields without padding or separators.
Every size is an unsigned 64-bit big-endian integer. A frame consists of a byte
size followed by exactly that many bytes. Container sizes count elements or pairs.

| Tag | Value | Payload |
|---|---|---|
| `i` | Integer | One sign byte (0 for nonnegative, 1 for negative), then a frame containing the shortest unsigned big-endian absolute magnitude. Zero has one magnitude byte, 00. |
| `f` | Finite float | Eight big-endian IEEE 754 binary64 bytes, preserving both signs of zero and subnormals. Reject NaN and both infinities. |
| `b` | Binary | A frame of arbitrary bytes. Text uses UTF-8 without normalization. |
| `a` | Atom | A frame of the UTF-8 name without a leading colon. The boolean and nil atoms have names `true`, `false`, `nil`. |
| `l` | Proper list | Count followed by the encoded elements in order. A keyword list is a list of two-element tuples, preserving duplicates. |
| `t` | Tuple | Count followed by the encoded elements in order. |
| `m` | Map | Pair count followed by encoded key, encoded value for each pair in ascending unsigned lexicographic order of the entire encoded key. |

Reject duplicate encoded keys. Allow all supported key types. Compare bytes
directly, as in [RFC 8949 §4.2.1](https://www.rfc-editor.org/rfc/rfc8949.html#section-4.2.1).
The [legacy length-first order](https://www.rfc-editor.org/rfc/rfc8949.html#section-4.2.3)
would change the result. Preserve distinctions between integer 1, float 1.0 and
boolean true, and between positive and negative zero
([OTP 27, OTP-18680](https://www.erlang.org/patches/otp-27.0)).
Use a sequence of pairs in languages whose dictionaries merge these keys.

`Orbital.Artifact.CanonicalTerm.encode/1` returns `{:ok, bytes}` without the
domain prefix. `digest/1` returns `{:ok, hex}`. Both reject process IDs, ports,
references, functions, improper lists and non-byte-aligned bitstrings with
`{:error, {:unsupported_term, path, kind}}`. Paths list keys and zero-based
indexes from the root. An invalid key has the marker `:map_key`.

## Structs and time

A struct is a map with the atom key `__struct__` and an atom value containing
the full module name, including `Elixir.`. Include every field, even defaults.
New fields in future releases deliberately change the identity. The following
layouts use atom keys and the calendar atom `Elixir.Calendar.ISO`.

| Module atom | Other entries |
|---|---|
| `Elixir.Date` | `calendar`, integer `year`, `month`, `day` |
| `Elixir.Time` | `calendar`, integer `hour`, `minute`, `second`, tuple `microsecond` containing integer value and decimal precision |
| `Elixir.NaiveDateTime` | Union of Date and Time entries, with one calendar |
| `Elixir.DateTime` | NaiveDateTime entries plus integer `utc_offset` and `std_offset` in seconds and binary `time_zone` and `zone_abbr` |

Keep the stored wall time, zone, calendar and precision. For example, zero
microseconds at millisecond precision is the tuple (0, 3).

The [Python reference](../../packages/orbital_artifact/dev/canonical_term.py)
uses native tuples, explicit atoms and map pairs. Run
`python3 -I packages/orbital_artifact/dev/canonical_term.py --check` at the
repository root to reproduce the [vectors](../../packages/orbital_artifact/dev/canonical_term.json).
Use `--generate` to rewrite them. Vector inputs use single-key objects to
identify decimal integers, hex float bits, hex bytes, atoms, tuples and maps.

## Checkpoint v2

Recreate v1 checkpoints at a new path with `--checkpoint`. Their runtime-specific
identities cannot be upgraded. Resume rejects them before checking the seal.

The runner builds the following components once per study.

- The manifest SHA-256 covers the original file bytes. The dataset lock keeps
  its canonical JSON digest over role, ref and selection sorted by role.
- Each scenario row has binary keys `scenario_index` (zero-based integer),
  `scenario_id` (binary) and `scenario_sha256` (typed digest of the scenario
  struct). The study digest covers the Study struct with these ordered rows
  replacing scenarios and projected options replacing propagator options.
- The model digest covers an atom-keyed map of `propagator` and `propagator_opts`.
  For NRLMSISE00, use the weather and ephemeris identities and the IERS
  timeline description in place of prepared data. Preserve option order.
  Direct checkpoint callers can supply their own model term.
- The run options digest covers the atom-keyed map of `reference_data_policy`,
  `central_body`, `ground_stations`, `targets`, `ground_track_crossings`,
  `eclipse_positions` (key and identity pairs), `campaign_environment`
  (provenance), `external_providers` and `timeout`. Timeouts can become saved
  failures. Concurrency, chunk size, run labels and repository revision can change.
- The implementation digest covers its binary-keyed object without `sha256`.
  Runtime fields record application versions, OTP, ERTS, Elixir, architecture
  and NIF API version. Code entries digest a list of module atom and raw BEAM
  MD5 tuples sorted by module name for each application. These are build
  identifiers only. Include the scenario runner and propagator applications
  and their transitive orbital dependencies. A standalone propagator gets
  its own tuple digest. Native entries hash bundled library bytes by application
  and filename. Remote workers must match before dispatch, alongside the
  separate dataset check.

The application fingerprint is cached per VM and assumes an immutable
installation. Restart workers after code or library changes. It cannot detect
hot reloads, arbitrary external native paths or changes inside opaque
callbacks. Direct callers must version their callback in the model input.

For `content_sha256`, remove that field from the decoded JSON object and
apply the typed digest. Objects have binary keys, arrays are lists, strings
are binaries, numbers retain integer or float type, booleans are atoms and
JSON null is the atom `null`. Payload SHA-256 covers the base64-decoded
bytes. Payloads remain Erlang external terms decoded in safe mode. Custom
result atoms must already exist on the reader. These checks detect accidental
changes and provide no authentication.
