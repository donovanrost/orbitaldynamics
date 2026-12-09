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
