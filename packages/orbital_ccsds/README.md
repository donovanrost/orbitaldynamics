# orbital_ccsds

`Orbital.Ccsds` reads and writes CCSDS Orbit Parameter (OPM), Orbit Mean-elements (OMM) and Orbit Ephemeris (OEM) messages, versions 2.0 and 3.0, Orbit Comprehensive Messages (OCM) version 3.0, Tracking Data Messages (TDM), versions 1.0 and 2.0, Conjunction Data Messages (CDM), Attitude Comprehensive Messages (ACM) version 2.0, and Attitude Parameter and Ephemeris Messages (APM and AEM), versions 1.0 and 2.0. It depends on `orbital_foundation` and includes a shared XML reader.

```elixir
{:ok, message} = Orbital.Ccsds.decode(File.read!("trajectory.oem"))
{:ok, row} = Orbital.Ccsds.Oem.History.fetch(hd(message.segments).states, 0)
{:ok, xml} = Orbital.Ccsds.Oem.encode(message, format: :xml)
```

The orbit and tracking families have `decode/2`, `encode/2` and `encode_to_iodata/2`. Encoding defaults to KVN and preserves the header version. New orbit message headers default to 3.0 and new tracking message headers to 2.0. Use `version:` for explicit conversion. `decode_ndm/2` reads an XML collection of the supported families in source order. Failures carry a reason, keyword and source line when available.

Segment metadata and data-block maps use CCSDS keywords. Numeric values use the table units. Enumerating OEM states yields tuples containing epoch text, three position components in km, three velocity components in km/s and optionally three accelerations in km/s². Covariances store the lower triangle as a 21-element tuple in row-major order. A missing covariance frame inherits the segment frame. KVN OEM covariances use six numeric rows. OPM and OMM use named components.

The SANA time-system keywords `GALILEO`, `BEIDOU` and `GLONASS` resolve to
`:galileo`, `:beidou` and `:glonass`. For GLONASS 02:59:60 use
`Orbital.Foundation.Glonass.parse/2` on the original text. Count conversion
returns `:unrepresentable_utc_leap_second`. Elapsed-time calculations use the
same UTC publication for both civil scales. See [navigation system time](../orbital_foundation/README.md#navigation-system-time).

Epoch strings retain their original precision and scale. `Epoch.to_epoch/2` explicitly converts supported calendar labels to Foundation coordinates. For an inserted UTC second use `Epoch.to_tai/1`. A UTC count cannot represent :60 and returns `:unrepresentable_utc_leap_second`. `Epoch.elapsed/3` accepts an origin in the same scale and accounts for known UTC leap seconds. `Epoch.format/2` formats a Foundation epoch with six fractional digits by default. UTC elapsed-time calculations return `:utc_beyond_table` past the leap-second table expiry. Integer identifiers are represented as numbers and written in decimal without leading zeros. Mission-relative clocks retain their text. Frame and centre names remain available verbatim. `Frame.resolve/3` maps Earth-centred EME2000, GCRF, TEME and generic ITRF to `Orbital.Foundation.Frame` structs. The SANA definitions select FK5 for MOD/MOD_EARTH and TOD/TOD_EARTH. TDR, GTOD and GRC select rotating Greenwich true of date. Use `convention: :iau_2006_2000a` for producers using the short MOD and TOD labels for modern axes. `Frame.earth_label/2` applies the same convention on output.

The readers enforce block order, required fields, unique scalar fields and declared units. Orbit and tracking keywords within a block may arrive in any order. Writers emit table order. Except for OCM and ACM, writers enforce the 254-byte KVN line-length limit. The OPM, OMM, OEM and tracking writers round floating-point mantissas to at most sixteen digits. Input may contain more digits. Combined XML writing, propagation and covariance frame transformations are outside this package.

The syntax and NDM modules contain the number and epoch handling, structured errors and common header, segment and covariance representations. The ODM grammar and its KVN and XML readers and writers live under `odm/`. Annex examples and pinned Orekit exchanges are in the test fixtures. [Orbit Data Messages](https://ccsds.org/Pubs/502x0b3e1.pdf)

## Orbit Ephemeris Message

Use `Oem.decode_file/2` for a collected ephemeris without a whole-file input
binary. Each `Oem.Segment` contains metadata, comments and two enumerable
histories, `states` and `covariances`. Use `Enum.count/1`, `Enum.at/2` or
`Oem.History.fetch/2` for constant-time access. Indices start at zero.
Construct a segment with `Oem.Segment.new!(metadata, rows, covariances, comments)`.
The last two arguments are optional. Rebuild the segment when changing its
time system. The constructor validates the rows as it packs them.

```elixir
alias Orbital.Ccsds.Oem
{:ok, message} = Oem.decode_file("trajectory.oem")
segment = hd(message.segments)
{:ok, row} = Oem.History.fetch(segment.states, 0)
{:ok, seconds, fs} = Oem.History.time(segment.states, 0)
{:ok, vectors} = Oem.states(message, 0)
{:ok, matrices} = Oem.covariances(message, 0)
```

`History.time/2` reads the declared clock count in seconds and femtoseconds.
It reports a conversion error for leap labels and significant sub-femtosecond
digits. The original text and exact decimal ordering remain available in
the codec. `Oem.states/3` resolves the frame and returns Foundation state
vectors with position and velocity, converting civil instants to TAI.
This view requires a resolvable frame and scale. For acceleration or epochs
outside the conversion tables use the raw history. `Oem.covariances/2`
returns the matrices with their declared frames, units and comments.

The decoder accepts `format: :auto`, `:kvn` or `:xml` and a positive
`batch_size` (default 1024). Each batch stores contiguous binary64 components,
packed epoch text with byte offsets and two signed 64-bit time fields per
row. A PV row with a 23-byte time label uses 91 bytes of payload, plus a
four-byte final offset per batch. A uniform PVA batch adds 24 bytes per row.
Mixed batches pad missing accelerations and store a presence byte so even
alternating widths preserve their shape. Covariance rows use 21 components
and a sparse table for declared attributes and comments.

```elixir
chunks = File.stream!("trajectory.oem", 65_536)
{:ok, count} = Oem.reduce(chunks, 0, fn
  {:states, _index, batch}, n -> n + batch.count
  _, n -> n
end)
```

`Oem.stream/2` emits the same events lazily and raises `ParseError` on
failure. For a push source use `Oem.Decoder.new/1`, `feed/4` and `finish/3`.
Events carry the header, each segment's metadata and comments, groups of
state comments, packed state and covariance batches and the segment end.
See `Oem.Decoder` for payloads. Events describe a prefix until finish
succeeds. A counting fold retains a batch, framing state, the current
logical line or XML token, header, metadata, matrix and pending comment group.
The stream additionally buffers events produced by one input chunk.
The OEM reader rejects KVN physical lines over 1 MiB with `:invalid_line`,
including when a line spans multiple chunks. The writer enforces 254 bytes.

### OEM measurements

Warm medians of three runs on OTP 29 with two schedulers, in microseconds
per row. Inputs use one-second UTC labels with milliseconds and six decimal
components. XML includes units. The baseline retained a list of state tuples.
The current XML reader recognizes complete canonical state vectors directly.
Split rows and other syntax use the general XML reader.

| Input | Rows | Decode before | Decode packed | Encode before | Encode packed |
| --- | ---: | ---: | ---: | ---: | ---: |
| KVN | 100,000 | 3.68 | 3.41 | 2.12 | 1.08 |
| XML | 100,000 | 12.10 | 5.33 | 1.83 | 1.33 |
| KVN | 1,000,000 | 4.45 | 3.56 | 2.35 | 1.06 |
| XML | 1,000,000 | 13.48 | 5.61 | 2.20 | 1.23 |

Fresh VM peak RSS in MiB includes startup. The binary runs include the input
(82 MiB KVN or 256 MiB XML). File collection and counting folds use 64 KiB reads.

| Input | Binary before 1M | Binary packed 1M | File packed 1M | Fold 10k | Fold 100k | Fold 1M |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| KVN | 1437 | 272 | 191 | 86 | 92 | 90 |
| XML | 1611 | 447 | 188 | 87 | 90 | 86 |

## Orbit Comprehensive Message

`Orbital.Ccsds.Ocm` reads and writes OCM 3.0 in KVN and XML, including OCM
members of XML NDM collections. The target is [502.0-B-3](https://ccsds.org/publications/bluebooks/entry/3073/)
(April 2023 with EC1 and EC2), matching the published [SANA XML schemas](https://sanaregistry.org/r/ndmxml_unqualified/).
Technical Corrigendum 1 adds operator, emergency and SSA contacts, OWNER_URL,
covariance TRAJ_ID links and USER_DEFINED_COMPOSITION_ sequences. These extensions
are outside this grammar. The reader rejects the new keys and does not require
trajectory IDs in multi-history messages.

```elixir
alias Orbital.Ccsds.Ocm

{:ok, msg} = Ocm.decode_file("mission.ocm")
first = Enum.take(hd(msg.trajectories).rows, 2)
{:ok, states} = Ocm.states(msg, 0, gm: 398600.4415)
{:ok, xml} = Ocm.encode(msg, format: :xml)
```

There is one header and one metadata map with its own `comments` list.
`trajectories`, `covariances` and `maneuvers` are ordered lists of
`%Ndm.Comprehensive.Block{kind: kind, fields: fields, comments: comments, rows: rows}`.
`physical`, `perturbations`, `orbit_determination` and `user_defined` are single
blocks or `nil`. User fields use the full KVN spelling, including `USER_DEFINED_`. The writer sorts user keys, so source order is lost.
All sections after metadata are optional. Orbit determination requires perturbations.

Field maps use CCSDS strings and native units. Mandatory defaults are stored
and emitted, including UTC, EARTH, ICRF3, CARTPV, LTM, TNW_INERTIAL and CONTINUOUS.
`Ocm.effective_fields(msg, block)` adds conditional defaults such as interpolation
degree 3 and orbit revolution basis 0 without changing the transmitted fields.
SCLK requires both clock parameters. The XML writer observes the schema bounds
on day intervals, revolution numbers and angles even where the text is more permissive.
The writer limits floating-point mantissas to 16 digits, which can round
binary64 values. It rejects relative time tags that coincide after rounding.
OCM limits each KVN line to 1 MiB. KVN accepts free-text TRAJ_BASIS and
COV_BASIS. Both XML input and output require schema-enumerated values.

Rows are tuples beginning with an absolute epoch string or floating-point SI
seconds from EPOCH_TZERO. Numeric histories store batches of packed doubles
and indexed absolute labels with civil counts. Iterate `block.rows` directly or use `Ocm.rows(block)`
to materialize a list. Writers also accept plain tuple lists. Decoded models
compare directly with the same batch size. Compare enumerated rows across
different batch sizes or caller-built lists. Maneuver rows follow MAN_COMPOSITION,
with text deployment IDs and `:on` or `:off` switches. Exactly one time column
comes first. In agreement with the examples and Orekit, non-time columns keep
their declared order even when it differs from §6.2.8.16. MAN_UNITS excludes time.

### Incremental reading

```elixir
File.stream!("mission.ocm", 65_536)
|> Ocm.reduce(0, fn
  {:rows, :trajectory, _, rows}, count -> count + length(rows)
  _, count -> count
end)
```

`reduce/4` returns `{:ok, acc}` or `{:error, parse_error}`. `stream/2` emits the
same events lazily and raises on error. For push input, use `Ocm.Decoder.new/1`,
`feed(decoder, chunk, acc, sink)` and `finish(decoder, acc, sink)` as for TDM.
Options are `format: :auto | :kvn | :xml` and a positive `batch_size` (default
1024). A prefix remains provisional until finish succeeds.

* `{:header, header}` precedes `{:metadata, block}` and the data sections.
* A history emits `{:history_start, kind, index, block}`, batches of
  `{:rows, kind, index, tuples}` and `{:history_end, kind, index, count}`.
  Indices start at zero within each kind, also used in `ParseError.segment`.
* Single sections emit `{kind, block}` using their field names as atoms.

### Conversion

History accessors take zero-based indices and return tagged results.
[Orbital element](https://sanaregistry.org/r/orbital_elements/) and
[covariance](https://sanaregistry.org/r/orbital_covariance_matrix_types/) codes
determine widths and column units. Unknown codes fail at decode.

* `epoch/2` uses TAI for UTC and GLONASS instants, so offsets include inserted
  seconds. Other supported scales keep their labels. UT1 and SCLK cannot be
  converted here.
* `states/3` converts osculating CARTPV, CARTPVA and KEPLERIAN histories to
  Foundation state vectors. Acceleration remains in the source row. Keplerian
  conversion uses `gm:` in km³/s² or the perturbations GM. Position-only, mean,
  equinoctial, geodetic, spherical, Delaunay, Poincaré and on-station sets remain
  available as rows. Earth J2000 resolves as EME2000. ICRF3, numbered GCRF
  realizations, EFG and FIXED_EARTH remain unresolved.
* `covariances/2` yields tag and symmetric matrix pairs. It mirrors the covariance
  triangle for WCC and uses the lower half of FULL. Eigenvector sets instead
  yield dispersions and three vectors. No positive-definiteness check is made.
  `cartesian_covariances/2` converts CARTPV into CCSDS lower-triangle covariances.
* `burns/3` maps ΔV at the duration midpoint, or constant thrust with positive
  duration and specific impulse, applying THR_EFFIC. Rotating RSW/RTN and TNW
  are supported. Only impulses accept plain RSW, RTN, RIC or TNW and frozen local axes.
  For inertial axes, specify
  the matching `inertial_frame:` label and `center:` (default EARTH).
  Deployment, acceleration-only, interpolated thrust and duty cycles stay as rows.

### OCM measurements

Warm median of three in µs per row on OTP 29 with a one-million-word
minimum process heap (`+hms 1000000`). The 100,000 one-second CARTPV rows
use relative tags unless marked absolute. Covariances have 21 LTM entries.
The fold consumes 64 KiB file chunks. Binary decode includes the input.

| Input | Decode | Encode | Fold |
| --- | ---: | ---: | ---: |
| OCM KVN | 1.37 | 0.68 | 1.36 |
| OCM KVN absolute UTC | 1.59 | 0.84 | 1.50 |
| OCM XML | 2.15 | 0.67 | 2.06 |
| OCM XML absolute UTC | 2.33 | 0.91 | 2.21 |
| Covariance KVN | 2.55 | 1.60 | 2.38 |
| Covariance XML | 3.42 | 1.75 | 3.22 |

At one million relative-tag CARTPV rows, binary decode took 1.40 µs/row
for KVN and 2.13 for XML. Peak RSS in fresh VMs without Mix was 219 MiB
and 239 MiB respectively.

From `packages/orbital_bench`, run
`MIX_ENV=test mix run dev/ccsds.exs ocm /tmp/ocm.xml 100000 xml ocm`.
Select `kvn`, `xml` or `indented` and `ocm`, `absolute`, `cov`, `both` or `oem`.
For OEM use a basename containing `oem`. Use a `.kvn` suffix for KVN.
Then run `MIX_ENV=test ERL_FLAGS="+hms 1000000" /usr/bin/time -l mix run --no-compile dev/ccsds.exs ocm-measure /tmp/ocm.xml decode 3`,
substituting `encode`, `file`, `reduce` or `stream` for `decode`.
See the [Annex G fixtures and offline checks](test/fixtures/ocm/README.md).

## Combined XML messages

`decode_ndm/2` returns `{:ok, %Orbital.Ccsds.Ndm{}}`. Use `doc.messages` for the
ordered list, including repeated families. The optional root `message_id` and
`comments` precede the members. They are independent of each member's header.

```elixir
alias Orbital.Ccsds
{:ok, doc} = Ccsds.decode_ndm(File.read!("combined.xml"))
{:ok, data} = Ccsds.encode_ndm_to_iodata(doc, schema: "4.0.0")
File.write!("out.xml", data)
{:ok, xml} = Ccsds.encode_ndm(%Ccsds.Ndm{messages: [orbit, tracking]})
```

The collection must be nonempty. The XML writer emits one declaration,
unqualified elements and a single `xmlns:xsi` on the root. As in the annex
examples it omits the unused `ndm` prefix. Members have only `id` and `version`
attributes. Each family validates its own header and data. Originators, dates
and identifiers can differ. The iodata path retains the member elements
without flattening each document. [CCSDS 505.0-B-2 §§3.1, 4.14](https://ccsds.org/Pubs/505x0b2s.pdf)

The writer requires one common edition, even when the default `schema: nil`
omits the location hint. An explicit edition writes the corresponding
[SANA master URL](https://sanaregistry.org/r/ndmxml_unqualified/).
Use `schema: {"4.0.0", "local/master.xsd"}` for a mirror. The library never
fetches it. Compatibility checks cover family versions. Use the offline
schema validator for the full XML constraints.

| Edition | OPM, OMM, OEM | OCM | APM, AEM | ACM | TDM | CDM |
| --- | --- | --- | --- | --- | --- | --- |
| 2.0.0 | 2.0 | — | 1.0 | — | 2.0 | 1.0 |
| 3.0.0 | 3.0 | 3.0 | 1.0 | — | 2.0 | 1.0 |
| 4.0.0 | 3.0 | 3.0 | 2.0 | 2.0 | 2.0 | 1.0 |

Without a hint, draft CDM 2.0 can replace CDM 1.0 in the last row.
TDM 1.0 can appear only with other TDM 1.0 messages. Neither combination
has a pinned master. The reader accepts mixed versions that the writer
rejects. A conflict returns `:incompatible_versions` with the first conflicting
tag and one-based `ParseError.member`. Member validation errors also include
that position on read and write. XML scanner errors may carry only a line.
Orekit 13.1.7 reads the ordered members and root comments but rejects a root
`MESSAGE_ID`. Its ACM reader expects `SENSOR` where SANA uses `sensorData`.

## XML input and throughput

The reader accepts UTF-8 [XML 1.0](https://www.w3.org/TR/xml/) with an optional
BOM and declaration. It accepts comments, processing instructions, CDATA,
numeric character references and the five predefined entities. It rejects DTDs
and other entities. It never fetches a schema or resolves an external resource.
Elements can be unqualified or in `urn:ccsds:schema:ndmxml`. The reader resolves
[namespace prefixes](https://www.w3.org/TR/xml-names/) in scope and checks
attributes by expanded name. A default namespace applies only to elements.

Limits are 64 nested elements, 256 attributes per element (including namespace
declarations), and 1 MiB each for a start tag, attribute value or text field.
The start tag includes its attributes and delimiters. Splitting a field with
comments or CDATA does not reset its text limit. Limit violations return
`:invalid_xml` with the limit name and line. Field errors use the opening
line. Missing fields and OEM span checks use the closing line of the block.

The [XML benchmark](dev/ndm_xml_bench.exs) separates tokenization, decode
and encode stages. These G-07 OMM collection measurements are medians of
five fresh workers after warm-up on OTP 29 with two schedulers.

| OMM messages | Tokenize only (µs/message) | Decode (µs/message) |
| ---: | ---: | ---: |
| 1,000 | 18.52 | 81.89 |
| 10,000 | 19.17 | 100.60 |

OMM decoding costs 23% more per message at 10,000 than at 1,000.
Tokenization time per message is nearly flat. Retaining the result list
may increase garbage collection costs as the collection grows.

## General perturbations (GP) feeds

```elixir
alias Orbital.Ccsds.Omm
{:ok, message} = Omm.decode(one_kvn, profile: :gp_producer)
{:ok, results} = Omm.decode_all(kvn_or_xml, profile: :gp_producer)
{:ok, json_results} = Omm.decode_gp_json(json_bytes)
```

Both collection readers return one `{:ok, message}` or `{:error, parse_error}` per
record, in source order. A malformed document returns `{:error, parse_error}`.
`decode_all/2` recognizes individual messages, XML NDM collections and sequences
of KVN messages. Each KVN version keyword starts a record, so a bad record
preserves later records and physical line numbers. `decode/2` accepts one message.

Strict reading is the default. [CCSDS 502.0-B-3](https://ccsds.org/Pubs/502x0b3e1.pdf)
tables 4-1 and 4-2 and §§7.5.1, 7.5.6–7 require populated mandatory KVN fields
and a digit before the decimal point. Under `profile: :gp_producer` only, OMM
KVN and XML allow an explicitly blank `CREATION_DATE`, `ORIGINATOR`, `OBJECT_NAME`
or `OBJECT_ID`. The keyword must still be present. Its value becomes `nil`.
KVN also accepts real values such as `-.23E-6`. Each change appears in
`message.deviations` with its keyword, line and kind (`:blank_mandatory_value`
or `:leading_decimal_point`). Writers require complete mandatory fields.
For OPM, OMM and OEM XML, §8.1 defers to the XML schema. Finite double forms such as
`.5`, `5.` and `1E5` work in strict mode. Table 4-3 requires both motion
derivatives for SGP and PPT3. SGP4 uses BSTAR.

OPM, OMM and OEM XML writers use shortest round-trip binary64 decimals.
KVN retains the 16-digit mantissa limit. The
[typed mean-element adapters](../orbital_orbit_data/README.md#writing-mean-elements)
supply SGP4 and SGP4-XP fields, validate the caller's header and support
streaming SGP4 catalog export.

### Typed GP JSON

The [CelesTrak GP format](https://celestrak.org/NORAD/documentation/gp-data-formats.php)
uses a nonempty JSON array of flat objects. This is a producer format outside
CCSDS. The declaration rejects unknown or duplicate keys, quoted numbers,
empty strings and nested values. Optional keys can be absent or null.

| JSON type | Required | Optional |
| --- | --- | --- |
| String | EPOCH (UTC) | OBJECT_NAME, OBJECT_ID, CLASSIFICATION_TYPE |
| Nonnegative integer | NORAD_CAT_ID (up to 999999999) | EPHEMERIS_TYPE, ELEMENT_SET_NO, REV_AT_EPOCH |
| Number | MEAN_MOTION, ECCENTRICITY, INCLINATION, RA_OF_ASC_NODE, ARG_OF_PERICENTER, MEAN_ANOMALY, BSTAR, MEAN_MOTION_DOT, MEAN_MOTION_DDOT | |

The decoder uses OTP `:json`, converts real fields to floats and leaves the
header version, creation date and originator unset. `message.implied` identifies
the metadata supplied by convention (EARTH, TEME, UTC and SGP4). Missing names
and object IDs appear in deviations without a source line. Extended Space-Track
rows with additional columns or numeric strings are outside this declaration.

## Attitude data

```elixir
alias Orbital.Ccsds.Aem
{:ok, message} = Aem.decode(File.read!("attitude.aem"))
{:ok, segment} = Aem.attitude(hd(message.segments))
[{epoch_text, q_b_to_a, rate} | _] = segment.samples
{:ok, xml} = Aem.encode(message, format: :xml)
```

`Aem` and `Apm` read and write KVN and XML. Encoding uses the header version and defaults to KVN. New attitude messages default to 2.0. AEM samples store the epoch text followed by numeric columns in KVN wire order. Segment boundaries delimit interpolation. The attitude view includes the time system, start/stop and useable times, the original interpolation recommendation and both frame labels. APM keeps a single epoch and an ordered list of logical blocks. Its field pairs retain repeated Euler axes. `Apm.attitude/1` returns each block independently, including inertia, maneuvers and standalone angular velocity.

A Foundation quaternion uses Hamilton order `{w,x,y,z}`. Applying `Quaternion.rotate(q_b_to_a, v_b)` expresses the same vector in frame A. For A2B this requires scalar-first reordering of scalar-last input. For B2A the view also conjugates. Euler sequences are intrinsic and applied left to right. The wire model preserves the input quaternion. The view normalizes within an absolute norm tolerance of 0.001 and reports an error outside it. Frame classification follows the SANA celestial-body, orbit-relative and spacecraft-body registries. Unrecognized labels remain available for external resolution. [Attitude Data Messages, Annex F](https://ccsds.org/Pubs/504x0b2.pdf)

ADM v1 leaves the spin convention to the exchanging parties. The view assumes the edition 2 Annex F phase and nutation conventions for legacy spin data. A v1 AEM uses one time system throughout. The v2 reader checks span ordering across different clocks when the supplied scales have a known exact offset. It preserves independently validated segments when a cross-scale comparison requires unavailable clock information.

Angular velocity describes B relative to A in degrees per second. A rate tuple contains `:reported` or `:derived`, its component frame, and a three-vector. An omitted AEM angular-velocity frame is `:unspecified`. Derivatives and spin models yield instantaneous rates expressed in A. A sample with orientation alone has rate `:unavailable`. Legacy Euler-rate fields yield `:ambiguous` because the v1 rate wording admits different interpretations. KVN enforces section order, printable ASCII, line lengths and the unit for each supplied dimensional field. Schema and third-party reader differences are recorded alongside the fixtures. [Attitude examples and exchange checks](test/fixtures/adm/README.md)

### Attitude Comprehensive Message

`Orbital.Ccsds.Acm` reads and writes [ACM 2.0](https://ccsds.org/Pubs/504x0b2.pdf)
in KVN and XML. `Orbital.Ccsds.decode_ndm/2` accepts ACM alongside APM, AEM
and the other supported XML families.

```elixir
alias Orbital.Ccsds.{Acm, Ndm.Comprehensive.History}
{:ok, message} = Acm.decode_file("spacecraft.acm")
{:ok, row} = History.fetch(hd(message.attitudes).rows, 0)
{:ok, instant} = Acm.epoch(message, elem(row, 0))
{:ok, view} = Acm.attitudes(message, 0)
{:ok, xml} = Acm.encode(message, format: :xml)
```

`decode/2`, `decode_file/2`, `reduce/4`, `stream/2` and the push interface
`Acm.Decoder.new/1`, `feed/4`, `finish/3` share the [OCM event model](#incremental-reading).
Options are `format: :auto` (or `:kvn`, `:xml`) and `batch_size: 1024`.
The writer defaults to KVN. Use `encode_to_iodata/2` to avoid flattening.
ACM enforces table order, leading comments and a 1 MiB KVN line limit.
When supplied, ACM_DATA_ELEMENTS lists every block in order, including repeats.
START_TIME and STOP_TIME are checked against each other when comparable.
The reader does not infer a global span from different histories and maneuvers.

The message has a header, metadata and metadata comments. The lists
`attitudes`, `covariances` and `maneuvers` and optional `physical`, `determination`
and `user_defined` contain `Orbital.Ccsds.Ndm.Comprehensive.Block` structs.
Maneuvers are keyword blocks. The determination block stores its ordered
sensor field maps in `determination.children`. Sensor numbers must increase and may have gaps. USER keys retain
the USER_DEFINED_ prefix. Field names are strings and units follow section 5.

ATT and COV events carry lists of native tuples, with a time tag first.
Collected histories pack binary64 columns in indexed batches. `History.fetch/2`
and `History.time/2` use zero-based constant-time lookup. Time returns
`{:ok, relative_seconds}` or `{:ok, civil_seconds, femtoseconds}` for an absolute
label, with the same leap and precision errors as OEM. Enumerate `block.rows`
or use `Acm.rows(block)` to materialize a list. Plain lists are accepted on
write. Each history uses increasing absolute labels or increasing signed
seconds from EPOCH_TZERO. `Acm.epoch/2` resolves UTC and GLONASS to continuous TAI.

`Acm.attitudes/2` returns the endpoint labels and classes, time system and
`{tag, q_b_to_a, rate}` samples. Wire quaternions are scalar last. Euler angles
use intrinsic XYZ-axis sequences. The nine DCM entries are columns of the
A-to-B matrix. Conversion requires a positive determinant and each entry of
MᵀM within 0.001 of the identity. ANGVEL is reported in B. Quaternion and Euler
derivatives yield rates in A only with their corresponding orientation type.
Other pairings lack a transmitted quaternion sign or Euler branch and return
`:unsupported_derivative_pairing`. Gyro corrections yield `{:gyro_bias, vector}`.
Missing rates yield `:unavailable`. Rate-only ATT_TYPE values round-trip and
return `:unsupported_attitude_type` from the orientation view.
`Acm.covariances/2` returns type, frame, units and `{tag, diagonal}` samples.
The unit `"1"` denotes a dimensionless quaternion variance. As in OCM,
the writer retains signed zero, including `-0.0`, despite section 6.8.5.

| Wire difference | Codec behavior |
|---|---|
| CLASSIFICATION in metadata | KVN preserves it. XML output returns `:unrepresentable_xml`. Header classification works in both. |
| Explicit NONE in RATE_TYPE, RATE_STATES or AD COV_TYPE | XML output omits these optional values. KVN retains them. |
| Multiple maneuver purposes | Each named adjustment requires its target. XML output rejects multiple target groups because the schema permits one. |
| ATT_BASIS and COV_BASIS | KVN permits free text. XML requires a schema value. |
| TAIMUTC_TZERO in table 7-6 | Both formats use TAIMUTC_AT_TZERO from table 5-3 and the schema. |

[Annex examples and independent checks](test/fixtures/acm/README.md)

#### ACM measurements

Warm median of three in µs/row on OTP 29 with a one-million-word minimum
process heap. The generated history has relative tags, a quaternion and
angular velocity. File, fold and stream read 64 KiB chunks.

| Format | Rows | Decode | Encode | File | Fold | Stream |
|---|---:|---:|---:|---:|---:|---:|
| KVN | 100k | 1.53 | 0.83 | 1.60 | 1.50 | 1.49 |
| XML | 100k | 2.34 | 0.80 | 2.40 | 2.24 | 2.34 |
| KVN | 1M | 1.58 | 1.47 | 1.61 | 1.47 | 1.52 |
| XML | 1M | 2.45 | 1.26 | 2.40 | 2.38 | 2.28 |

Peak RSS in fresh VMs at 10k and 1M rows was 147 and 137 MiB for KVN fold,
138 and 118 MiB for KVN stream, 120 and 116 MiB for XML fold, and 120 and
116 MiB for XML stream. The full million-row binary decode peaked at 235 MiB
for KVN and 246 MiB for XML.

## Tracking data

```elixir
{:ok, pass} = Orbital.Ccsds.Tdm.decode(File.read!("tracking.tdm"))
segment = hd(pass.segments)
config = Orbital.Ccsds.Tdm.tracking(segment)
{config.path, config.range_units, Orbital.Ccsds.Tdm.series(segment, "RANGE")}
```

A segment stores metadata under its original keyword spelling, comments by section and observations as source-order triples of keyword, epoch text and value. The tracking view supplies participant indices, signal paths, integration and timetag references, delays and corrections. Missing time references stay `nil`. Range remains in its declared units (km by default). Use `Tdm.same_participant?/2` for case-insensitive name comparison with equivalent blanks and underscores. GNSS pseudorange and clock data travel in TDM. GNSS navigation solutions travel in OEM.

Phase counts retain decimal text and trailing zeros. An optional sign follows the fixed-point convention in §4.3.4. Exponent notation for phase is excluded by §4.3.11. Doppler counts are exact integers, including extended-size counters. XML also accepts exactly integral decimal or finite-range scientific notation for these counts. Ordinary measurements retain binary64 values, including accepted zero kelvin, signed RCS and signed STEC. Ordinary floating-point values are written with up to sixteen significant digits (§4.3.4–5). [Tracking Data Message](https://ccsds.org/Pubs/503x0b2c1.pdf)

Each keyword's observations must increase strictly in time within its segment. START_TIME and STOP_TIME always use UTC. The codec checks the reception and measurement span for UTC segments. Transmit frequency, frequency rate and phase records may lead reception by one-way light time (§3.4.9 and Figures E-10/E-11). Other scales retain their declared labels, and `Tdm.to_epoch/2` resolves supported ones on request. Orekit interprets the bounding epochs in the segment time system. [Orekit metadata parser](https://www.orekit.org/site-orekit-13.1.7/xref/org/orekit/files/ccsds/ndm/tdm/TdmMetadataKey.html)

The reader accepts metadata in any order, including documents with non-ASCII participant names. XML input accepts optional angle units in degrees and humidity units in percent. The writer omits those optional attributes for compatibility across schema editions. Run `python3 dev/tdm_schemas/validate.py FILE.xml` in this package to validate TDM 2.0 output against the pinned SANA 2.0.0, 3.0.0 and 4.0.0 masters. TDM 1.0 validation requires the archived schema set. Supply its local master with `--v1-master PATH`. [Annex examples and interoperability fixtures](test/fixtures/tdm/README.md)

### Incremental tracking input

Use a counting fold when the input or decoded message is too large to retain.

```elixir
alias Orbital.Ccsds.Tdm

{:ok, count} =
  File.stream!("tracking.tdm", 65_536)
  |> Tdm.reduce(0, fn
    {:observations, _index, rows}, total -> total + length(rows)
    _event, total -> total
  end, batch_size: 1024)
```

`Tdm.reduce/4` accepts an enumerable of binary chunks and returns `{:ok, accumulator}` or `{:error, %Orbital.Ccsds.ParseError{}}`. The exception gives the physical line (one-based), keyword, reason and segment index (zero-based, `nil` before the first segment). `Tdm.stream/2` emits the same events lazily, buffering events from one input chunk at a time, and raises on malformed input. File and source errors propagate from the enumerable. For push sources, start with `Tdm.Decoder.new/1`, pass the decoder, chunk, accumulator and callback to `feed/4`, then call `finish/3` with the final decoder, accumulator and callback. Only successful completion validates the entire message. A later error cannot undo side effects of an earlier callback.

| Event | When it arrives |
| --- | --- |
| `{:header, header}` | Once the header validates |
| `{:segment, index, segment}` | After metadata validation, with metadata comments and an empty observation list. Use `Tdm.tracking(segment)` here. |
| `{:observations, index, rows}` | A source-ordered batch of `{keyword, epoch_text, value}` triples, confined to one segment |
| `{:segment_end, index, data_comments}` | After any final partial batch, with the data comments in source order |

The defaults are `format: :auto` (or specify `:kvn` or `:xml`) and `batch_size: 1024` (any positive integer). Ordering and uniqueness checks span batches and reset for each segment. With a bounded consumer, memory depends on the chunk and batch sizes, open XML scopes, current metadata and per-keyword state. KVN lines are limited to 254 bytes. XML limits are 64 levels, 256 attributes per element and 1 MiB each for tags, attribute values, text, declarations, processing instructions and XML comments. Each TDM header, metadata section and data section accepts at most 16,384 COMMENT records and 1 MiB of combined comment text. Empty records count. These limits also apply to whole-message decoding. `Tdm.decode_file/2` reads 64 KiB chunks and returns the complete model, so its memory grows with observation count.

### Tracking decoder measurements

Each cell gives microseconds per observation and peak process RSS in MiB. The baseline is the previous whole-binary decoder. Binary timings exclude the file read. File, reduce and stream timings include it. The latter two consumers count observations. Each figure is the median of five fresh precompiled VMs with Elixir 1.20.4 and OTP 29.0.5, using 64 KiB reads and 1,024-row batches. RSS includes VM startup and was measured with `/usr/bin/time -l`. Mixed inputs interleave eight keywords per epoch. Single-channel inputs have one distinct epoch per row.

| Input | Rows | Baseline | Binary | File | Reduce | Stream |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| KVN mixed | 10,000 | 3.53 / 99.7 | 2.79 / 93.5 | 3.13 / 96.1 | 3.00 / 92.6 | 3.13 / 92.7 |
| KVN mixed | 100,000 | 2.87 / 166.7 | 1.54 / 131.1 | 1.69 / 122.5 | 1.53 / 93.6 | 1.57 / 93.5 |
| KVN mixed | 1,000,000 | 3.26 / 759.2 | 1.53 / 566.5 | 1.54 / 429.0 | 1.37 / 94.2 | 1.36 / 95.5 |
| XML mixed | 10,000 | 6.13 / 103.3 | 3.58 / 93.0 | 3.92 / 97.4 | 3.74 / 94.2 | 3.81 / 94.1 |
| XML mixed | 100,000 | 6.07 / 162.4 | 1.92 / 120.5 | 2.09 / 117.3 | 2.02 / 93.6 | 2.00 / 93.9 |
| XML mixed | 1,000,000 | 7.21 / 790.3 | 1.83 / 503.8 | 1.88 / 363.4 | 1.78 / 94.2 | 1.82 / 95.3 |
| KVN single | 10,000 | 3.94 / 100.1 | 2.88 / 96.1 | 3.19 / 97.5 | 3.09 / 93.6 | 3.12 / 94.1 |
| KVN single | 100,000 | 3.49 / 160.1 | 1.65 / 152.8 | 2.03 / 151.3 | 1.59 / 93.7 | 1.62 / 94.0 |
| KVN single | 1,000,000 | 4.11 / 678.2 | 1.58 / 641.8 | 1.68 / 695.2 | 1.46 / 94.9 | 1.47 / 94.6 |
| XML single | 10,000 | 6.80 / 102.1 | 3.72 / 96.4 | 4.01 / 100.1 | 3.87 / 93.2 | 3.89 / 93.1 |
| XML single | 100,000 | 6.70 / 169.8 | 2.11 / 157.6 | 2.44 / 156.4 | 2.11 / 93.9 | 2.13 / 95.6 |
| XML single | 1,000,000 | 8.27 / 825.9 | 2.02 / 669.7 | 2.06 / 486.4 | 1.93 / 94.0 | 2.02 / 94.5 |
| XML indented | 100,000 | 11.39 / 173.7 | 2.04 / 140.2 | 2.18 / 116.2 | 2.11 / 94.1 | 2.19 / 94.3 |
| XML indented | 1,000,000 | 13.46 / 838.1 | 1.95 / 553.5 | 1.99 / 362.8 | 1.92 / 93.9 | 1.93 / 94.8 |

`Tdm.decode/2` temporarily raises the calling process's minimum binary heap threshold when needed to accommodate a large live input. It restores the original setting on return or error. The generic XML entry points `Orbital.Ccsds.decode/2` and `decode_ndm/2` do not adjust this threshold, so their timings can differ on large inputs. For large inputs, use `reduce` or `stream` to avoid retaining the model. Use `decode_file` if you need the model and want to avoid holding the entire input binary.

To reproduce the workload, run `TDM_BENCH_OUTPUT=/tmp/pass.xml MIX_ENV=test mix run dev/ccsds.exs tdm 1000000 xml mixed` from `packages/orbital_bench`. Select `kvn`, `xml` or `indented` (XML with two spaces per nesting level) and `mixed` or `single`. In a fresh VM run `MIX_ENV=test mix run --no-compile dev/ccsds.exs tdm-decode /tmp/pass.xml reduce` with mode `decode`, `file`, `reduce` or `stream`. Run `tdm-digest /tmp/pass.xml` separately to hash the deterministic model without including serialization in the peak. Running under Mix adds project startup overhead to RSS.

## Conjunction data

```elixir
alias Orbital.Ccsds.Cdm
{:ok, event} = Cdm.decode(File.read!("conjunction.cdm"))
{primary, secondary} = event.objects
{:ok, epoch} = Cdm.tca(event)
{primary.metadata["CATALOG_NAME"], primary.metadata["OBJECT_DESIGNATOR"]}
{Cdm.relative_velocity(event), secondary.covariance.values, event.relative["COLLISION_PROBABILITY"]}
```

The reader accepts KVN, XML and CDM members of XML NDM collections. The declared version selects CCSDS 508.0-B-1 with Technical Corrigendum 2 (1.0) or the pinned March 2024 CCSDS 508.0-P-1.1 draft profile (2.0). Each profile checks field order, required fields, units and covariance completeness. Free-text spelling, identifiers and UTC epoch text survive decoding. Originator, message, catalog and object identifiers preserve interior blanks, including repeated blanks. CDM 1.0 requires a YYYY-NNNP international designator with one to three capital letters after the launch number, or UNKNOWN. The draft carries this field as free text. Comments are grouped by logical block. In KVN the following field identifies the block. [Blue Book](https://ccsds.org/Pubs/508x0b1e2c2.pdf) · [Pink Book draft](https://ccsds.org/wp-content/uploads/gravity_forms/9-6f599803174a64f5da08b9814720b5c4/2025/02/508x0p11.pdf)

Object states are six-tuples in km and km/s in the declared reference frame. Relative state components use metres and m/s in OBJECT1's RTN frame. Each covariance has its own frame and representation. A lower triangle is a row-major tuple of 21, 28, 36 or 45 elements in the table's metre-based units. The first 21 elements are always the position/velocity block. The draft also supports alternate XYZ matrices, three sigmas with their nine eigenvector components, covariance scale factors, DCP vectors and hard-body inputs. Reported probabilities are scalars or, with draft percentiles, ordered tuples. The reader preserves supplied zeroes. Missing optional fields remain absent.

CDM 1.0 XML uses the unit-attribute policy of the SANA NDM/XML 4.0.0 schema. For example, omitting the miss-distance unit implies metres. Cartesian state and covariance elements require units. In KVN, all dimensional values require their table units. [Published examples and independent checks](test/fixtures/cdm/README.md)

### Writing conjunction messages

```elixir
alias Orbital.Ccsds.Cdm
{:ok, message} = Cdm.decode(File.read!("input.cdm"))
{:ok, kvn} = Cdm.encode(message)
{:ok, data} = Cdm.encode_to_iodata(message, format: :xml)
```

Both writers preserve the header version and reject a different `version:`.
They emit table units, original validated epoch text and numbers at the shared
16-digit precision, including signed zero. The draft supports XYZ and
sigma/eigenvector alternatives alongside RTN, percentile probabilities,
additional covariance data and ordered user fields. The draft XML follows
Tables 4-1 and 4-2. Its referenced schema is unpublished.

Output is strict. Producer corrections use their interpreted values, and
deviation records are omitted. Negative drag area per mass or SEDR fails
validation. XML requires all six relative vector components if any are present.
KVN requires printable ASCII and at most 254 bytes per line. A data-level
comment or a comment in an otherwise empty XML block attaches to the next
field's block in KVN. A trailing comment with no following field in that
object is rejected so it cannot move to another object or to user data.
See the [offline exchange checks](test/fixtures/cdm/README.md) for the draft
features that require special handling in other readers.

### Civil coordination profile

`Orbital.Ccsds.Cdm.Coordination` reads Release 2.1 of the coordination profile into the same `%Cdm{}` as the CCSDS reader. The wire version is 2.0. Use this entry point explicitly. The ordinary CCSDS codecs retain their own rules.

```elixir
alias Orbital.Ccsds.Cdm.Coordination

{:ok, cdm} = Coordination.decode(bytes, format: :kvn)
chunks = File.stream!(path, 65_536)
Coordination.reduce(chunks, 0, fn
  {:ok, _cdm}, count -> count + 1
  {:error, error}, _count -> raise error
end, format: :csv)
```

`decode/2` accepts exactly one message. The default `:json` accepts a flat object, adjacent or whitespace-separated objects, an array or the published `tracssCdms` array wrapper. All JSON field values are strings. `:csv` uses a header row with the same keys and supports doubled quotes, embedded commas and newlines, LF and CRLF. For these two formats, `reduce/4` folds arbitrary binary chunks into `{:ok, acc}`. `stream/2` yields the same tagged records lazily. Record errors yield `{:error, error}` and allow the next record to be read. Syntax or envelope errors invalidate the document. On these errors `reduce/4` returns `{:error, error}` and `stream/2` raises `ParseError`. Discard partial results on a document error. Errors carry the one-based member and source keyword, plus a physical line for CSV, KVN and XML when available. For KVN and XML object errors, `segment` identifies object 1 or 2.

`:kvn` uses repeated OBJECT sections. `:xml` accepts one cdm element, optionally inside tracssCdms, using the printed layout or the service schema layout. JSON supports ITRF and EME2000. Other formats require ITRF. Both objects must use the same frame. No frame transformation is applied.

The flat formats use SAT1_ and SAT2_ for the two objects. Relative fields remain unprefixed. CONJUNCTION_ID joins the relative fields, and density uncertainty, screening source and sensitivity vectors go into each object's covariance metadata. The reader normalises spaced object labels, converts maneuverability N/A to UNKNOWN and merges agreeing correlation identifiers. Empty values mean absence. The full header, relative requirements, both states and both 21-term RTN covariance triangles are required. User-defined extensions accept `USER_DEFINED_` followed by uppercase letters, digits or underscores and retain their source order. Unknown, duplicate, contradictory and superseded draft keys are errors.

Epochs are UTC. State vectors use km and km/s. Relative vectors and covariance use metre-based units. Unit labels must agree with the published units even when the value is empty. A populated JSON `_UNIT` sibling requires its base key. Every CSV unit column requires a corresponding value column. Screen dimensions default to km in JSON, CSV and KVN. XML requires explicit m or km. The model always stores screen dimensions in metres. This profile permits screen shapes without entry and exit times. Strict CCSDS writing checks those conditions and can reject the result. There is no profile writer.

See the [pinned sources, examples, independent checks and streaming measurements](test/fixtures/coordination/README.md).

### Folding CDM collections

`Orbital.Ccsds.Cdm.Collection.reduce(chunks, acc, fun, profile: :strict)` accepts binary chunks of a CDM-only XML NDM document. The callback receives `{:ok, cdm}` or `{:error, parse_error}` followed by the accumulator. It returns the next accumulator. The fold returns `{:ok, acc}` only after the document closes. Discard partial results on a document error. A CDM field error skips the rest of that member while XML syntax validation continues. Use `profile: :producer` for producer deviations. The push interface has `new/3`, `feed/2` and `finish/1` and raises on document errors.

### Reading producer CDMs

Strict decoding is the default. For the conventions found in the pinned [NASA CARA test inputs](../orbital_conjunction/test/fixtures/cara/README.md), opt in explicitly.

```elixir
{:ok, cdm} = Orbital.Ccsds.Cdm.decode(bytes, profile: :producer)
for d <- cdm.deviations, do: {d.line, d.object, d.keyword, d.supplied, d.interpretation}
```

Use `cdm_profile: :producer` with `Orbital.Ccsds.decode/2` or `decode_ndm/2`. In a mixed XML collection this option affects only CDMs. Each message keeps its own deviations in source order. Line numbers start at one and refer to the KVN field or XML opening tag. Object numbers are 1 and 2, or nil for relative fields. Each entry keeps the trimmed source token (after XML decoding), supplied unit, interpreted unit, kind and interpretation.

| Source field | Producer interpretation |
|---|---|
| `RELATIVE_VELOCITY_R/T/N` labelled `m` | Read as m/s without rescaling or changing the sign. Direction is unverified. |
| Literal `NaN` in `RECOMMENDED_OD_SPAN`, `ACTUAL_OD_SPAN`, `OBS_AVAILABLE`, `OBS_USED`, `TRACKS_AVAILABLE`, `TRACKS_USED`, `RESIDUALS_ACCEPTED`, `WEIGHTED_RMS`, `AREA_PC`, `CD_AREA_OVER_MASS`, `CR_AREA_OVER_MASS` or `SEDR` | Omit the key from the decoded map. Units, ordering and duplicates are still checked. |
| CDM 1.0 `INTERNATIONAL_DESIGNATOR` of `NONE`, `NaN` or the object's own all-digit `OBJECT_DESIGNATOR` | Record `UNKNOWN`. |
| KVN `RESIDUALS_ACCEPTED` ending in a space and a lone `[` | Apply percent and check the range 0–100. XML uses a unit attribute and has no corresponding exception. |
| Negative `CD_AREA_OVER_MASS` or `SEDR` | Keep the signed estimate. The [SANA schema](https://sanaregistry.org/r/ndmxml_unqualified/ndmxml-2.0.0-cdm-1.0.xsd) requires nonnegative values in strict mode. |

**Check vector direction before use.** In all 18 mislabeled CARA examples, both relative position and velocity match object 1 minus object 2 in object 1's RTN frame. [CCSDS 508.0-B-1, section 3](https://ccsds.org/Pubs/508x0b1e2c2.pdf#page=18) specifies object 2 relative to object 1. The reader preserves the supplied components. Agreement with relative speed cannot establish direction.

Run `tools/test orbital_ccsds --jobs 1` and `tools/gate orbital_ccsds` from the workspace root.

Moon-centred OEM and OPM preserve TDB epochs in both encodings.
`Frame.resolve/3` recognizes MOON with ICRF, EME2000, MOON_ME or MOON_PA440.
The [SANA registry](https://www.sanaregistry.org/r/celestial_body_reference_frames/?page=2&per_page=25)
defines MOON_MEIAUE as a quasi-inertial node-of-epoch frame, so it remains
unresolved. The codec preserves unrecognized names without transforming states.
