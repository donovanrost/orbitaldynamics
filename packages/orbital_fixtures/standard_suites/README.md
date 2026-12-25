# Standard reference suites

The model validation report reads each suite offline. Each `dataset.json` pins the
exact member list, sizes and SHA-256 digests. The [index](index.json) covers every truth collection in the workspace. It pins
each descriptor separately, including tool versions and licence metadata. Shared files
live here and owning packages link to them. Regenerate only from the declared
upstream releases. From `packages/orbital_artifact`, run
`mix orbital.dataset.seal --check /absolute/bundle/path` after regeneration.
For an intentional change only, review the differences, rerun without `--check`,
then update the index and affected model records.

* **ERFA routines.** Download the v2.0.1 C validation program and run the extractor from this directory. The extractor verifies the upstream SHA-256 before selecting named inputs, expected values and tolerances. Source spans refer to the upstream C file. ERFA 2.0.1 was built from SOFA 20231011 under BSD-3-Clause. The scalar epoch conversions retain the 100 ns budget for a binary64 count of seconds. [ERFA v2.0.1](https://github.com/liberfa/erfa/tree/v2.0.1)
* **PyERFA frames and time.** The generated frame states use a fixed EOP and UTC epoch. The TT/TDB rows contain TT seconds, UT1 fraction, geocentric and three topocentric TDB−TT offsets, TCG−TT and geocentric TCB−TT in seconds. Use Python 3.11.18 with the pinned wheels. Pass `--daily` to `frames/tdb.py` for the full 1900–2100 grid on stdout. [PyERFA v2.0.1.5](https://github.com/liberfa/pyerfa/tree/v2.0.1.5)
* **Vallado.** The TLEs and printed TEME vectors are the unmodified python-sgp4 2.25 distribution files. The extraction script verifies both files from the installed distribution before copying their bytes. The PyERFA reductions consume those printed states independently. The extended-arc bound and propagated error-code checks are documented in the [SGP4 package](../../orbital_sgp4/README.md).
* **CARA.** The CARA generator reads the pinned upstream checkout. Its separate upstream manifest identifies the original data files. The standard suite pins the extracted 53 CDMs, Alfano probabilities and the two NASA licence texts. The owning package documents the extraction command and input conventions. [CARA fixture notes](../../orbital_conjunction/test/fixtures/cara/README.md)

From this directory, regenerate the ERFA and PyERFA cases with:

```sh
curl -fL https://raw.githubusercontent.com/liberfa/erfa/v2.0.1/src/t_erfa_c.c -o /tmp/t_erfa_c.c
python erfa/extract.py /tmp/t_erfa_c.c
python -m pip install pyerfa==2.0.1.5 numpy==2.4.6 sgp4==2.25
python frames/frame_reference.py
python frames/tdb.py
python vallado/extract.py
python vallado/frames.py
```

From `packages/orbital_dynamics`, run `MIX_ENV=test mix orbital.evidence.validation_report` to regenerate the JSON and Markdown reports. Each source names its dataset reference and version. The report distinguishes isolated frame checks from the SGP4 paths that also execute a terrestrial transformation.
