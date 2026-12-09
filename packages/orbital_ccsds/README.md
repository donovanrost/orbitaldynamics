# orbital_ccsds

`Orbital.Ccsds` reads CCSDS Orbit Parameter (OPM), Orbit Mean-elements (OMM) and Orbit Ephemeris (OEM) messages, versions 2.0 and 3.0, and Tracking Data Messages (TDM), versions 1.0 and 2.0. It depends on `orbital_foundation` and uses OTP xmerl for XML.

```elixir
{:ok, message} = Orbital.Ccsds.decode(File.read!("trajectory.oem"))
{:ok, rows} = Orbital.Ccsds.Oem.states(message, 0)
{:ok, xml} = Orbital.Ccsds.Oem.encode(message, format: :xml)
```

Each family has `decode/2`, `encode/2` and `encode_to_iodata/2`. Encoding defaults to KVN and preserves the header version. New orbit message headers default to 3.0 and new tracking message headers to 2.0. Use `version:` for explicit conversion. `decode_ndm/2` reads an XML collection of the four supported families in source order. Failures carry a reason, keyword and source line when available.

Segment metadata and data-block maps use CCSDS keywords. Numeric values use the table units. OEM samples are tuples containing epoch text, three position components in km, three velocity components in km/s and optionally three accelerations in km/s². Covariances store the lower triangle as a 21-element tuple in row-major order. A missing covariance frame inherits the segment frame. KVN OEM covariances use six numeric rows. OPM and OMM use named components.

Epoch strings retain their original precision and scale. `Epoch.to_epoch/2` explicitly converts supported calendar labels to Foundation coordinates. `Epoch.elapsed/3` accepts an origin in the same scale and accounts for known UTC leap seconds. `Epoch.format/2` formats a Foundation epoch with six fractional digits by default. UTC elapsed-time calculations return `:utc_beyond_table` past the leap-second table expiry. Integer identifiers are represented as numbers and written in decimal without leading zeros. Mission-relative clocks retain their text. Frame and centre names remain available verbatim. `Frame.resolve/3` maps Earth-centred EME2000, GCRF, TEME and generic ITRF to `Orbital.Foundation.Frame` structs. MOD and TOD require the IAU 2006/2000A convention option.

The readers enforce block order, required fields, unique scalar fields and declared units. Keywords within a block may arrive in any order. Writers emit table order and enforce the 254-byte KVN line-length limit. Writers round floating-point mantissas to at most sixteen digits. Input may contain more digits. Blank mandatory catalogue headers and leading-decimal numbers produce validation errors. Combined XML writing, propagation and covariance frame transformations are outside this package.

The syntax and NDM modules contain the number and epoch handling, structured errors and common header, segment and covariance representations. The ODM grammar and its KVN and XML readers and writers live under `odm/`. Annex examples and pinned Orekit exchanges are in the test fixtures. [Orbit Data Messages](https://ccsds.org/Pubs/502x0b3e1.pdf)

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

Run `tools/test orbital_ccsds --jobs 1` and `tools/gate orbital_ccsds` from the workspace root.
