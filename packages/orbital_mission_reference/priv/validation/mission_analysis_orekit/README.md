# Matched-input Orekit baseline

This independent numerical check covers the single illumination reference orbit
and its spherical geometry. It is not a registered general external-truth case,
a validation of Reflect Orbital operations, or an optics/attitude validation.
See [trade studies](../../../../orbital_mission_analysis/docs/mission_planning/trade_studies.md) for measured
errors, acceptance tolerances and the exact evidence boundary.

## Inputs and implementation

- `case.properties`: Earth/J2 constants, initial circular elements and target.
- `environment.csv`: elapsed SI seconds, Earth angle, and supplied Sun directions
  from the existing content-verified campaign provider.
- `inputs.json`: complete baseline configuration and environment provenance.
  Host-dependent file paths are omitted; content identities remain.
- `MissionBaseline.java`: Orekit 13.1.7 element conversion, adaptive
  Dormand–Prince 8(5,3) integration, topocentric range/elevation, target solar
  elevation, off-nadir geometry and cylindrical shadow evaluation.
- `dependencies.lock`: exact Maven JAR hashes for Orekit and Hipparchus 4.0.3.
- `generate.sh`: pinned ARM64 Maven/Java image and dependency verification.
- `reference-output.csv`: independent output, 301 sampled rows over 6,000 seconds.
- `dataset.json`: source/input/output content manifest pinned in `BaselineCheck`.

The position/velocity adaptive absolute tolerances are 1e-5 m and 1e-8 m/s,
relative tolerances 1e-13, and step bounds 0.001–30 seconds. Orekit supplies
Newtonian gravity and the explicit J2 perturbation. There is no drag.

EME2000 axes are identified with repository J2000 axes for this matched-input
comparison. Orekit uses a dummy TAI epoch and elapsed seconds. Supplied Sun and
Earth-angle rows are evaluated at the exact sample epochs; no solar ephemeris,
Earth-orientation or time conversion is inferred by Java. The input inclination
and RAAN are imported estimates, so this does not check the SSO design equation.

## Verify and reproduce

From the repository root, ordinary verification is offline:

```sh
mix orbital.mission.check_baseline --output tmp/baseline_check.json
```

To reproduce the independent output (requires Docker/network; downloads only
hash-verified JARs into a disposable directory):

```sh
priv/validation/mission_analysis_orekit/generate.sh tmp/orekit_reference.csv
cmp priv/validation/mission_analysis_orekit/reference-output.csv tmp/orekit_reference.csv
```

The bundle preserves the original exporter as a checksummed record of the
scalar rotation inputs used for this comparison. The current provider emits
a full Earth orientation matrix. Use the archived CSV and JSON for replay.
The historical exporter requires the original scalar provider.

Updating this baseline requires reviewing changed physical inputs and independent
results, resealing the descriptor, and intentionally updating its pinned
digest in `BaselineCheck`. The tolerances are fixed acceptance thresholds, not
values automatically fit to a new result.

Orekit references:
[project and documentation](https://www.orekit.org/),
[J2-only perturbation API](https://test.orekit.org/site-orekit-13.1.2/apidocs/org/orekit/forces/gravity/J2OnlyPerturbation.html),
[topocentric frame API](https://test.orekit.org/site-orekit-13.0.3/apidocs/org/orekit/frames/TopocentricFrame.html).

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
