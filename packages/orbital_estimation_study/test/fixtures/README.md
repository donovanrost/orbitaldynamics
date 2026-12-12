# Reference fit

The GNSS input contains thirteen samples from a circular 7,000 km orbit at
60 s intervals, with independent Gaussian noise generated with Python
`random.Random(714)`, position sigma 0.003 km and velocity sigma 0.000015 km/s.
One radial-coordinate observation has an extra 0.15 km offset and the last
sample is disabled. The initial guess has a 0.8 km along-track offset.

From the package directory regenerate with
`mix orbital.studies.run --manifest test/fixtures/manifest.json --output test/fixtures/reference/solution.json`.
The KVN and XML exports carry the Cartesian marginal. The reference XML passed
xmllint using both SHA-256-pinned SANA NDM/XML 3.0.0 and 4.0.0 master schemas:

```sh
python3 ../orbital_ccsds/dev/tdm_schemas/validate.py --master-version 3.0.0 --master-version 4.0.0 test/fixtures/reference/*.xml
```

The station tracking fixture separately exercises segment identity and grouping.
