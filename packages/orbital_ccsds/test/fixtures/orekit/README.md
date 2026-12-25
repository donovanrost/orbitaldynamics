# Orekit exchange fixtures

Orekit 13.1.7 reads the Annex G inputs and writes both encodings. Its JSON summaries record SI values and counts from the parsed Java objects. The physical OEM uses the 25 EME2000 rows from the pinned Orekit ITRF mission baseline in orbital_evidence. The seed conversion divides SI vectors by 1,000 and adds elapsed seconds to the UTC origin. Orekit parses and writes that seed through its OEM model.

Run `./generate.sh` with Docker, Python 3, Elixir and network access. The image is pinned by digest and used Temurin OpenJDK 21.0.9+10. The locks identify all jars, the UTC history and the small DE405 test excerpt used to resolve celestial bodies. The second exchange runs the Elixir writers, then asks Orekit to parse their exact output. Tests compare the resulting summaries in both directions and regenerate the Elixir bytes offline.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.

Run `test/fixtures/orekit/cdm.sh CACHE` from the package for the offline CDM and combined XML exchange. The cache must contain `jars/` and `data/` matching both locks, and the pinned image must be present locally. The harness compares the generated CDM SI summaries with the [reference cases](../cdm/README.md) and checks the ordered Java constituent types in five combined documents. It uses the NDM reader only. Orekit 13.1.7's NDM writer has no CDM branch.
