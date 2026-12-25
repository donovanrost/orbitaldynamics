# Geometric Sun and Moon reference states

Orekit 13.1.7 and Hipparchus 4.0.3 evaluate the native DE440 release independently of the
SPK reader. The 1,024 rows cover 128 epochs for each of TDB and UTC, two bodies and two
Earth-centred frames. Columns carry geometric position in km and velocity in km/s. Epochs
are coordinate seconds from noon on 2000-01-01 in the named scale.

Put the JPL file in a data directory as `lnxp1550.440`. Its SHA-256 is
`29915576d0a6555766b99485ac3056ee415e86df4fce282611c31afb329ad062`.
[JPL native DE440 binary](https://ssd.jpl.nasa.gov/ftp/eph/planets/Linux/de440/linux_p1550p2650.440)

Include Orekit's `UTC-TAI.history` with SHA-256
`518db19dfd8ee6847dd3397ac8baf626894794c572184eabf0c178cfaa4df36d`.
With the pinned jars in a separate directory and JDK 21, regenerate using

```sh
java -cp 'jars/*' Generate.java data > reference.csv
```

The ICRF-aligned TDB comparison allows a 1 mm floor for the two numerical
paths. EME2000 adds 1.5 picoradians times distance for the difference between Orekit's
frame-bias realization and the repository's IAU 2006 bias. UTC adds 30 microseconds times
speed for the difference between the two time-scale models. All velocity errors must stay
under one micrometre per second.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
