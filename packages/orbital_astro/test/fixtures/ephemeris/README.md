# DE440s verification excerpt

The Orbital Dynamics project maintainers produced this derivative for testing. Its fourteen
segments retain the original coefficients over 2025-12-01 through 2027-01-01 TDB. The parent
32,726,016-byte file was published on 2020-12-21 with SHA-256
`c1c7feeab882263fc493a9d5a5b2ddd71b54826cdf65d8d17a76126b260a49f2`.
[NAIF DE440s kernel](https://naif.jpl.nasa.gov/pub/naif/generic_kernels/spk/planets/de440s.bsp)

Reproduce with jplephem 2.24 and Python 3. The final command replaces producer attribution in
the derivative's file record, comments and segment identifiers. NAIF permits kernel redistribution
and specifies attribution for modified kernels. [NAIF redistribution rules](https://naif.jpl.nasa.gov/naif/rules.html)

```sh
python -m jplephem excerpt 2025/12/01 2027/01/01 de440s.bsp de440s-excerpt.bsp
python attribute_excerpt.py de440s-excerpt.bsp
```

The monthly coordinate checks are the verbatim rows in this window from JPL's native DE440
verification file. To run every supported row within a larger kernel's coverage, set
`DE440_KERNEL` and `DE440_TESTPO` to the two local files when running the astro tests.
[JPL testpo.440](https://ssd.jpl.nasa.gov/ftp/eph/planets/ascii/de440/testpo.440)

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
