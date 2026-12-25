# Conjunction message examples

The transcriptions retain the printed field order, values and malformed assignments. Page furniture and indentation are omitted. The tests apply the edits in [`cdm_examples.exs`](../../../dev/cdm_examples.exs) before comparing the decoded data. The Blue Book and the March 2024 draft use different covariance keywords and XML wrappers. [CCSDS 508.0-B-1 TC2](https://ccsds.org/Pubs/508x0b1e2c2.pdf) · [CCSDS 508.0-P-1.1](https://ccsds.org/wp-content/uploads/gravity_forms/9-6f599803174a64f5da08b9814720b5c4/2025/02/508x0p11.pdf)

| Transcription | First violation as printed | Edits for the positive case |
|---|---|---|
| b1c2-1, §3.6.2 | Unicode minus in INTERNATIONAL_DESIGNATOR | Use ASCII hyphen/minus throughout. |
| b1c2-2, §3.6.3 | Colon before fractional seconds in START_SCREEN_PERIOD | Repair both screening timestamps and the TRACKS USED keyword. |
| b1c2-3, §3.6.4 | Colon before fractional seconds in START_SCREEN_PERIOD | Repair the screening timestamps. |
| b1c2-4, §4.4 | Accepted | None. |
| p11-1, G1.2 | Unicode minus in INTERNATIONAL_DESIGNATOR | Use ASCII hyphen/minus. |
| p11-2, G1.3 | Colon before fractional seconds in START_SCREEN_PERIOD | Repair timestamps and the spaced tracks keyword where present. Move OBJECT2's INCLINATION after PERIAPSIS_ALTITUDE. |
| p11-3, G1.4 | Colon before fractional seconds in START_SCREEN_PERIOD | Repair timestamps. Write percentiles as integers, join the wrapped eigenvector and DCP arrays, insert the missing DCP equals signs and move the units after the last vector component. |
| p11-4, G2 | Legacy covarianceMatrix wrapper | Use the draft Table 4-1 covarianceMatrixRTN wrapper. |

## Independent verification

The JSON files contain Orekit 13.1.7's TCA, miss distance, Cartesian positions and velocities in SI, and every finite lower-triangular entry supplied in the examples. The alternate example also includes the XYZ lower triangle and sigma/eigenvector array. The Java reader uses the package's SHA-256-pinned JARs, time data and Docker image. Run `test/fixtures/orekit/cdm.sh CACHE` with the local locked jars and data from the package to regenerate the comparisons in a temporary directory. Tests compare values to the source fields and the checked-in oracle results.

Orekit accepts HBR in a 1.0 message. This reader gates it on 2.0. For G1.4, Orekit accepts one Pc and expects the DCP arrays without units. The oracle-only copy uses the middle reported Pc and removes the DCP unit annotations. The reader tests use the complete draft inputs. Orekit rejects the draft XML physicalParameters wrapper. The G2 state and RTN values match the §4.4 oracle. [Orekit CDM reader](https://www.orekit.org/site-orekit-13.1.7/apidocs/org/orekit/files/ccsds/ndm/cdm/CdmParser.html)

All four re-encoded Blue Book examples validate against the pinned SANA 2.0.0, 3.0.0 and 4.0.0 masters. Removing the MISS_DISTANCE unit succeeds only with 4.0.0. Removing the X unit fails against each master. Run `python3 dev/tdm_schemas/validate.py test/fixtures/cdm/b1c2-4.xml` from the package. Draft 2.0 XML tests use the published draft grammar. [SANA XML schemas](https://sanaregistry.org/r/ndmxml_unqualified/)

## Producer samples

The table gives the first strict result for the original bytes at the pinned commits. The [offline CARA regression](../../../../orbital_conjunction/test/cara_producer_test.exs) checks all 34 NASA test inputs and all 53 workbook messages. Alfano01 and Frisbee01 each have three unit corrections, two international designators mapped to UNKNOWN and 24 absent numeric fields. Both relative vectors in the 18 mislabeled inputs use object 1 minus object 2 in object 1’s RTN frame. The producer profile preserves those signs. Offline tests exercise synthetic operator metadata, comments, opaque identifiers and Earth-fixed states. Free text retains its original case, including mixed-case originators in 1.0. The shared finite number reader accepts additional decimal places. CSpOC covariance terms with leading zeroes exceed a literal 16-digit count while retaining at most 16 significant digits.

| Upstream file | SHA-256 | Reader result |
|---|---|---|
| [ION_SCV8_vs_STARLINK_1233](https://github.com/CS-SI/Orekit/blob/cc18cc16de92ef36159114113cfbb042ae88d0db/src/test/resources/ccsds/cdm/ION_SCV8_vs_STARLINK_1233.txt) | `c92571feadc2b1092afd985591729ef8d2daf7ed4241b107e1561cbea3221f75` | Accepted, including ITRF, URLs, mixed case and exclusion-radius comments. |
| [AlfanoTestCase01](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DataFiles/SampleCDMs/AlfanoTestCase01.cdm) | `1dab2db35266a7c91e4b67165c09ba45d2d4c1b54f3601be5dd1d040e2c3ab19` | Line 11, RELATIVE_VELOCITY_R supplied in m. |
| [FrisbeeMaxPcTestCase_Test01](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DataFiles/SampleCDMs/FrisbeeMaxPcTestCase_Test01.cdm) | `54448b9874cd37d386da3da5a490c403d32cdf7b22584531acebc245c5a6a60d` | Line 11, RELATIVE_VELOCITY_R supplied in m. |
| [OmitronTestCase_Test07_NonPDCovariance](https://github.com/nasa/CARA_Analysis_Tools/blob/4d1d54e69f8c425084c6b9dba0ff76ed9201badd/DataFiles/SampleCDMs/OmitronTestCase_Test07_NonPDCovariance.cdm) | `ddb62be74ceaa06f385f1e36b0704ac9b6d3c69ddf7b2acbaf489e2d9b77a4bf` | Accepted. The reader preserves the non-positive-definite covariance. |

## Reproducing the XML checks

From the package, create an empty output directory and run
`mix run dev/cdm_reference.exs OUT`. Use a local cache containing the files
listed in `dev/tdm_schemas/schemas.sha256`. The validator checks every digest.

```sh
python3 dev/tdm_schemas/validate.py --offline --cache CACHE --master-version 2.0.0 OUT/b1c2-*.xml OUT/legacy.xml
python3 dev/tdm_schemas/validate.py --offline --cache CACHE --master-version 3.0.0 OUT/b1c2-*.xml OUT/g21.xml OUT/g22.xml
python3 dev/tdm_schemas/validate.py --offline --cache CACHE --master-version 4.0.0 OUT/b1c2-*.xml OUT/g21.xml OUT/g22.xml OUT/g12.xml OUT/mixed.xml
```

The 3.0.0 master rejects G-12 and the 4.0.0 master rejects the legacy OMM
collection because their member versions differ from the fixed attributes.
