# UTC publications

- [leap-seconds.list](https://data.iana.org/time-zones/tzdb/leap-seconds.list), retrieved 2026-12-09, is the IERS publication distributed by IANA. The file declares its contents public domain. It supplies all integer steps from 1972 and the expiry date.
- [tai-utc.dat](https://maia.usno.navy.mil/ser7/tai-utc.dat), retrieved 2026-12-25, is U.S. Naval Observatory data (U.S. government work, public domain in the United States). Only its 1961–1971 rates and offsets are used for conversion. Its later rows cross-check the modern publication.
- The 1960 base follows the 5 ms adjustment in the 1992 Explanatory Supplement §2.58.1, as documented in [ERFA dat](https://github.com/liberfa/erfa/blob/master/src/dat.c).

Both snapshots are unmodified. The compiler checks their SHA-256 digests and the list's internal checksum. Update the pinned digest and retrieval date with each replacement.
