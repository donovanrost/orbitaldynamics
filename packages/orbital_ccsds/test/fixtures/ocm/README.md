# Orbit Comprehensive Message examples

The numbered files transcribe [CCSDS 502.0-B-3, Annex G](https://ccsds.org/publications/bluebooks/entry/3073/),
figures G-15 through G-20 and G-22. Pagination, omission markers and
continuation markers are removed, wrapped lines joined, padding normalized
and split minus signs reunited with their numbers. The fixtures preserve
the printed errors. [Example helpers](../../support/ocm_examples.ex) apply
the following edits in memory.

| Figure | Correction |
| --- | --- |
| G-15 | Declare CARTPVA for the nine values instead of defaulting to CARTPV. |
| G-16 | Add the leading zero to the KVN UT1 offset. |
| G-17 | Change `ISP THR_MAG_SIGMA` to `THR_ISP, THR_MAG_SIGMA` and remove the time unit from the second MAN_UNITS. |
| G-18 | Write eccentricity as `0.03` in KVN. |
| G-19 and G-20 | None. XML accepts a leading decimal point. |
| G-22 | Insert the missing comma after TIME_RELATIVE. Only the collection test inserts a synthetic 100 kg mass in the OPM to satisfy its maneuver requirement. |

## Schema validation

The unqualified [SANA registry](https://sanaregistry.org/r/ndmxml_unqualified/)
and the downloaded OCM schema headers state no redistribution licence.
The schemas stay outside the repository. The [digest lock](../../../dev/tdm_schemas/schemas.sha256)
pins every file imported by the 3.0.0 and 4.0.0 masters. From the package,
run the first command once and the second for offline checks.

```sh
MIX_ENV=test mix run dev/validate_ocm.exs "$HOME/.cache/ndm"
MIX_ENV=test mix run dev/validate_ocm.exs "$HOME/.cache/ndm" --offline
```

Both commands validate all seven OCM outputs and a synthetic all-fields
message with both maneuver tables and all five covariance orderings.
The masters require explicit elements for mandatory defaults. XML day
intervals are nonnegative, angles lie in [−360,360), and revolution
numbers are nonnegative integers in the intersection of the two grammars.

The XML user type permits interleaved comments. Both readers follow the
text rule that comments precede the user fields. The writer sorts user keys.

## Independent exchange

`exchange.kvn` is a synthetic EME2000 example. The [pinned harness](../orekit/README.md)
runs Orekit 13.1.7 with local data. It writes both formats, then reads
the library's re-encodings. The tests compare position, semi-major axis,
off-diagonal covariance, thrust and deployment ΔV in SI units against
the sealed summaries. A one-day relative offset range keeps all trajectory
rows in the same time representation. A zero range would emit a relative
zero followed by absolute dates. Orekit's angle conversion also changes
the last bit of the 30 degree node. The 16-digit writer rounds it back to 30 degrees. The parser was checked offline against
both writer formats for every repaired figure, including the OCM member of G-22.
