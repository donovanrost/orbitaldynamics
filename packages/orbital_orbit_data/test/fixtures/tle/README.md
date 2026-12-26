SGP4-VER.TLE is the original AIAA 2006-6753 verification input as distributed
with python-sgp4 2.25. Keep its CRLF bytes and appended verification parameters.
The SHA-256 and oracle regeneration procedure are in
[the generator](../../../dev/tle_oracle.py). The 33 records include a repeated
catalog number with a different verification interval. Five checksum digits
are stale in the three deliberate propagation error cases.
[Vallado et al.](https://celestrak.org/publications/AIAA/2006-6753/)

The VANGUARD 1 TLE and KVN are independent CelesTrak GP responses for catalog
number 5 retrieved on 2026-12-09. They share epoch and set number. The KVN
retains extra B* digits and has empty mandatory header fields. The test supplies
its own header and prepends a zero to decimal fractions for the strict CCSDS
decoder. These substitutions preserve every published element value.
[CelesTrak GP formats](https://celestrak.org/NORAD/documentation/gp-data-formats.php)

The companion tcppver.out contains the original TEME position and velocity
vectors. Its SHA-256 is 687bf28dbe52df86e8e60ab5cb4a08d1aa3dbcaf4e63b1f7ab95f044fbe3833b.
The [SGP4 package](../../../../orbital_sgp4/README.md) describes the comparison and error cases.

[active.tle](active.tle) contains 36 two-line records from the
[public active GP feed](https://celestrak.org/NORAD/elements/gp.php?GROUP=active&FORMAT=tle)
retrieved 2026-12-26. We kept the first 23 pairs and sampled high eccentricities,
large revolution numbers and zero drag, removing duplicates and names and using LF.
SHA-256 is 2d5d5e5b7211c23ee3f4a0f2e149b22c95d861484c2d60499893f301c2c4d724.
All 36 pairs are canonical. The 33 verification records have 33 run-control
suffixes, 25 minus-zero second derivative exponents, two minus-zero B* exponents,
one blank ephemeris type and five stale checksums. The writer changes these
spellings and recomputes checksums. The separate VANGUARD name loses its padding
by default. Alpha-5, missing set numbers, positive exponents and calendar
boundaries are covered by synthetic test cases.
