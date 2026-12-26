# Portable checkpoint identities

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
