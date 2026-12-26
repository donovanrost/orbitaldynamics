# Civil coordination CDM examples

The edition is **TraCSS-Spec-001 Release 2.1**, approved 8 July 2025. Table 1 defines the forms and frames. Table 2 specifies keywords, units and UTC. The files declare message version 2.0. The live interface documents were retrieved 26 December 2026 UTC. All reads and tests are offline.

| Source | SHA-256 |
|---|---|
| [Approved specification](https://www.space.commerce.gov/wp-content/uploads/2026/01/TraCSS-Spec-001-v2.1_CDM.pdf) | `d8172f5febbbf46953478f1b3b60a589e6865f2c7cf34f4f920ff50d58cab1d3` |
| [Earlier upload without the cover](https://space.commerce.gov/wp-content/uploads/2025/07/TraCSS-_CDM_Spec_Version_2.1.pdf) | `eac6468577b5ab45a9ace8b7a2fbcc35f76067b376c3a28fe92949cf0ff8b153` |
| [Superseded draft](https://space.commerce.gov/wp-content/uploads/2025/04/Conjunction-Data-Message-CDM-Specification-for-Traffic-Coordination-System-for-Space-Draft-TraCSS-Spec-001.pdf) | `c887e691bb49682245dd9ca7e152254d09f05e2c73a3bc21827234192d628f1e` |
| [Metadata API, KVN template and key list](https://api.tracss.gov/metadata/api-docs) | `069871380875af2ad43ea225bb6d53a9025a6220777351b6992c376ac0c7c8d1` |
| [Bulk API](https://api.tracss.gov/bulkdata/api-docs) | `fe2d3691c4755aea8d55ab5f1587389e9368c908110e976a8df317e7d6744f42` |
| [Download script showing array and adjacent-object handling](https://api.tracss.gov/bulkdata/scripts/pull_bulk_cdms.py) | `e09c0eac6af4cfd942c0bf134374beca87b06a43c0895d336ab1c6d2fcf94495` |
| [CDM XML schema](https://api.tracss.gov/metadata/schemas/xsd/download/ndmxml-4.0.0-cdm-2.0.xsd) | `35c02d95734d3b6ce0da48a5b534d83456c38b43f69acb75cc40d8a647c8d3e1` |
| [Common XML types](https://api.tracss.gov/metadata/schemas/xsd/download/ndmxml-4.0.0-common-4.0.xsd) | `644f2f5e25ad24396121cd3e377f816478f7a07c39fba878159b3793f9ca32e8` |

## Transcription and derivation

Page furniture and invisible break characters were removed. Wrapped names and tags were rejoined, prose and vector whitespace reduced to single spaces, and indentation normalised. These edits apply to the fixtures only.

| File | Source and edits |
|---|---|
| [fixed.json](fixed.json) | §3.4. Use ASCII quotes, close the second maneuverability string, insert commas after screening sources and remove the trailing comma. |
| [inertial.json](inertial.json) | §3.5. Apply the same punctuation repairs where needed. Only the frame labels differ from §3.4. The copied Cartesian values cannot verify a frame transformation. |
| [example.xml](example.xml) | §3.3. Normalise quotes, delete the stray quote in CTDOT_R, trim element padding, omit the declaration and serialise empty elements as self-closing. Preserve the printed hierarchy and state comment. |
| [derived.kvn](derived.kvn) | Derived from §3.4 in the metadata API template's notation. Drop prefixes and blank values, use CCSDS_CDM_VERS, bracketed units, km screen dimensions, percent residuals and m/sec for the sensitivity velocity. |
| [derived.csv](derived.csv) | Derived from §3.4 in source order with a header and CSV quoting. Table 1 describes CSV as the fixed-frame JSON fields in CSV form. No valued KVN or CSV example accompanies the specification. |

The [reader tests](../../coordination_test.exs) also adapt the printed XML to the service layout in memory. They add the default namespace and outer wrapper, rename physicalParameters to additionalParameters, move the density, source and sensitivity fields there from covarianceMatrix and move userDefinedParameters from the second segment to the body. This checks both layouts without requiring general XSD validation.

The approved examples flatten relative fields at top level. The draft's object-prefixed relative vectors, angle and screen fields are rejected. The header's CONJUNCTION_ID maps to relative metadata. Dimensionless Mahalanobis distance tolerates the printed m label. The metadata XML template includes empty elements with units. An empty value with a valid label remains absent. A populated JSON unit without a base key or a CSV unit column without its value column is an error. Screen values 0.4/12/12 km agree with 400/12000/12000 m in XML. Conversion shifts the decimal exponent before rounding to binary64.

## Independent checks

Run `python3 dev/coordination_reference.py` from the package to regenerate both derived files and the [fixed](fixed.expected.json) and [XML](xml.expected.json) reference values. The [Python reference](../../../dev/coordination_reference.py) uses only the standard library. It parses XML leaves per segment, reads the derived CSV and KVN back, packs the RTN lower triangles by row and checks the two JSON forms against each other. Tests compare all normalised fields exactly. They also check the fixed-frame states against the published RTN vectors, miss distance and speed to 1 m or 1 m/s, using inertial velocity v + ω × r with ω = 7.292115 × 10⁻⁵ rad/s along the polar axis.

After blank removal, XML lacks maximum probability and its method, both orbit centres, object 2 operations status, mass and HBR, and object 1 gravity, atmosphere, third-body, solar pressure, tide and thrust settings. It adds the object 1 state comment and capitalises the second screening source differently. The tests assert this exact difference set. Empty operator contacts and omitted contacts agree.

## Streaming measurements

Apple M1 Pro, OTP 29.0.5, Elixir 1.20.4, two schedulers, 64 KiB chunks, one run per fresh VM. The [benchmark](../../../dev/coordination_bench.exs) varies the first designator and X coordinate and uses compact newline-delimited JSON or a CSV file with one header. Throughput includes file reads and validation. MB is decimal. Memory columns show warm idle → peak in MB. RSS uses ps and macOS time -l. BEAM uses total allocated memory sampled every 25 ms and at completion, so short peaks may be missed. The two measures account for memory differently.

| Form | Fold | Messages | Bytes/message | µs/message | Messages/s | MB/s | RSS MB | BEAM MB |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| JSON | count | 10,000 | 9,349 | 211.1 | 4,737 | 44.3 | 126.3 → 128.5 | 63.1 → 63.9 |
| JSON | count | 100,000 | 9,349 | 212.3 | 4,711 | 44.0 | 128.3 → 131.0 | 63.1 → 63.9 |
| JSON | collect | 100,000 | 9,349 | 223.8 | 4,468 | 41.8 | 128.1 → 2,280.5 | 63.1 → 2,528.2 |
| CSV | count | 10,000 | 3,074.5 | 195.5 | 5,116 | 15.7 | 127.5 → 140.2 | 63.1 → 64.8 |
| CSV | count | 100,000 | 3,074.1 | 193.3 | 5,172 | 15.9 | 129.5 → 142.2 | 63.0 → 66.2 |
| CSV | collect | 100,000 | 3,074.1 | 282.8 | 3,536 | 10.9 | 127.7 → 3,169.7 | 63.1 → 3,033.9 |

The counting fold holds only the current parser state and a bounded batch of results. Retaining every decoded message grows the accumulator with the corpus. The reference-size test checks every binary for retained input and finds equal heap sizes for equivalent messages. The different collection peaks are consistent with heap growth and garbage collection timing. The JSON counting run fell short of the 50 MB/s target. Both counting runs at 100,000 stayed below the 100 MB RSS growth target. Single-message averages over 3,000 reads were 316.5 µs for profile KVN (6,019 bytes), 350.4 µs for XML (11,477 bytes) and 288.0 µs for strict CCSDS KVN ([repaired draft G1.3](../cdm/README.md), 12,733 bytes). These inputs have different field sets.

From the package directory, use a temporary directory with space for about 1.4 GB. Collection can require several GB of RAM.

```sh
export ERL_FLAGS='+S 2:2'
dir=$(mktemp -d)
mix run dev/coordination_bench.exs single
for form in json csv; do
  for n in 10000 100000; do
    mix run dev/coordination_bench.exs "$form" prepare "$n" "$dir"
    /usr/bin/time -l mix run dev/coordination_bench.exs "$form" count "$n" "$dir"
  done
  /usr/bin/time -l mix run dev/coordination_bench.exs "$form" collect 100000 "$dir"
done
```
