# Tracking data examples

The e01 through e23 fixtures transcribe Figures E-1 through E-23 of the [Tracking Data Message Blue Book, Issue 2 including Technical Corrigendum 1](https://ccsds.org/Pubs/503x0b2c1.pdf). Printable data, comments, ordering and precision follow the figures. Typesetting indentation and blank lines have been removed, and wrapped schema URLs rejoined. E-21 retains the quotation marks in the first participant name. E-23 retains five participant indices, including repeated names.

Five printed examples are negative fixtures.

| Figure | First violation |
| --- | --- |
| E-7 | CREATION_DATE ends at minutes. Seconds are mandatory. |
| E-10 | The transmit time has four digits in the seconds field. The transmit observation also precedes START_TIME. A test repairs both fields to exercise the intended differenced Doppler pass. |
| E-11 | Both differenced segments contain a transmit observation earlier than their declared start. |
| E-16 | CREATION_DATE ends at minutes. |
| E-17 | EPHEMERIS_NAME lacks its required participant index. The last RCS observation also repeats the previous RCS epoch. |

The synthetic exchange.kvn exercises a sequential RU ranging pass and a differenced pass with both paths. It supplies an explicit positive integration interval because Orekit emits a zero interval when the keyword is absent. Its KVN writer also emits a decimal point on integer Doppler counts. The generator exercises this observation in Orekit XML output and in both encodings read by Orekit. The Orekit range converter is the identity for RU. Each checked-in JSON summary contains Orekit's SI measurement and UTC epoch for every observation. Phase comparisons allow two binary64 rounding units relative to the value. The native codec separately tests exact decimal phase text.

The generator uses the dependency and input digests in the [Orekit exchange harness](../orekit/README.md). It also verifies both TDM 1.0 encodings of E-4 with Orekit.
