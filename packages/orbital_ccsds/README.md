# orbital_ccsds

`Orbital.Ccsds` reads CCSDS Orbit Parameter (OPM), Orbit Mean-elements (OMM) and Orbit Ephemeris (OEM) messages, versions 2.0 and 3.0. It depends on `orbital_foundation` and uses OTP xmerl for XML.

```elixir
{:ok, message} = Orbital.Ccsds.decode(File.read!("trajectory.oem"))
{:ok, rows} = Orbital.Ccsds.Oem.states(message, 0)
{:ok, xml} = Orbital.Ccsds.Oem.encode(message, format: :xml)
```

Each family has `decode/2`, `encode/2` and `encode_to_iodata/2`. Encoding defaults to KVN and preserves the header version. New headers default to 3.0. Use `version:` for explicit conversion. `decode_ndm/2` reads an XML collection of the three supported families in source order. Failures carry a reason, keyword and source line when available.

Segment metadata and data-block maps use CCSDS keywords. Numeric values use the table units. OEM samples are tuples containing epoch text, three position components in km, three velocity components in km/s and optionally three accelerations in km/s². Covariances store the lower triangle as a 21-element tuple in row-major order. A missing covariance frame inherits the segment frame. KVN OEM covariances use six numeric rows. OPM and OMM use named components.

Epoch strings retain their original precision and scale. `Epoch.to_epoch/2` explicitly converts supported calendar labels to Foundation coordinates. `Epoch.elapsed/3` accepts an origin in the same scale and accounts for known UTC leap seconds. `Epoch.format/2` formats a Foundation epoch with six fractional digits by default. UTC elapsed-time calculations return `:utc_beyond_table` past the leap-second table expiry. Integer identifiers are represented as numbers and written in decimal without leading zeros. Mission-relative clocks retain their text. Frame and centre names remain available verbatim. `Frame.resolve/3` maps Earth-centred EME2000, GCRF, TEME and generic ITRF to `Orbital.Foundation.Frame` structs. MOD and TOD require the IAU 2006/2000A convention option.

The readers enforce block order, required fields, unique scalar fields and declared units. Keywords within a block may arrive in any order. Writers emit table order, enforce the KVN line-length limit and round floating-point mantissas to at most sixteen digits. Input may contain more digits. Blank mandatory catalogue headers and leading-decimal numbers produce validation errors. Combined XML writing, propagation and covariance frame transformations are outside this package.

The syntax and NDM modules contain the number and epoch handling, structured errors and common header, segment and covariance representations. The ODM grammar and its KVN and XML readers and writers live under `odm/`. Annex examples and pinned Orekit exchanges are in the test fixtures. [Orbit Data Messages](https://ccsds.org/Pubs/502x0b3e1.pdf)

Run `tools/test orbital_ccsds --jobs 1` and `tools/gate orbital_ccsds` from the workspace root.
