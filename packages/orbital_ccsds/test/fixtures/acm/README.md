# ACM examples and independent checks

The examples follow [CCSDS 504.0-B-2, Annex G](https://ccsds.org/Pubs/504x0b2.pdf).
Line padding was removed. The rendered pages confirm contiguous signs and
exponents in G-7 and G-8, so no numeric repairs were needed.

| Figure | Transcription |
|---|---|
| G-6 | Removed the omitted-record placeholder. The first Q3 is 0.41309. |
| G-7 | Removed two omitted-record placeholders and corrected sensor 2's SENSOR_USED_ to SENSOR_USED. Kept sensor numbers 1, 2, 5, 6. |
| G-8 | Retained the printed TAI offset, mixed-case contact and signed physical quantities. |
| G-9 | Removed the omitted-record placeholder. Kept sensor numbers 2, 4, 7. |
| [G-12](../adm/g12.xml) | Read the ACM directly from the combined XML. Kept SC_BODY and first Q3 0.41390 as printed. |

From the package directory, run `MIX_ENV=test mix run dev/acm/validate.exs CACHE`
with the [pinned schema cache](../../../dev/tdm_schemas/schemas.sha256).
This checks the five examples, the exchange and an all-fields model against
the offline SANA 4.0.0 master. The schema files stay outside the repository.

## Independent exchange

Run `dev/acm/exchange.sh CACHE` with the cached Java image from
[the ADM harness](../orekit/adm.sh) and local `jars/` and `data/` directories
matching its locks. The script verifies the pins, writes both formats from
[the synthetic input](exchange.kvn) and runs Orekit 13.1.7 with networking
disabled. Its [Java reader and writer](../../../dev/acm/AcmExchange.java)
must return identical KVN and XML summaries before replacing the
[sealed reference](../adm/orekit/acm.json) and writer outputs. Follow the
[sealing procedure](../orekit/README.md) after intentional changes.

Orekit requires contiguous sensor numbers starting at 1, so the exchange uses
1 and 2. It uses SENSOR as its XML wrapper instead of the schema's sensorData.
The harness reads an unchanged XML variant without sensors and changes just
the wrapper for the full XML comparison. The reverse test restores sensorData
and moves EULER_ROT_SEQ after ATT_TYPE in both formats. It checks rejection
of the original out-of-order files. Orekit also emits zero process noise for
unspecified values.

The oracle records every ATT and COV offset from EPOCH_TZERO. The tests
compare these with differences of Foundation instants, including a second
row at +12.375 s, a negative covariance offset and an absolute UTC label at
+62.125 s. The Orekit writer uses a 30 s relative-time threshold so that
all rows in each history use the same time representation.

The comparison uses the raw A-to-B action on three unit vectors for both
endpoint orders, with a component tolerance of 5 × 10⁻¹⁵. Rates in B agree
within 10⁻¹³ deg/s. Gyro bias is compared as raw SI values because Orekit
cannot convert it to angular coordinates. Tests also compare covariance
diagonals in SI, physical properties, maneuver times and targets, estimator
dimensions and sensor noise and frequency.
