# Earth-orientation reference data

The fixed-width excerpts preserve complete daily records from the astropy-iers-data distribution of USNO finals2000A.all, retrieved on 2026-12-09. The full snapshot has SHA-256 `e39100e6c73bfac1c56ec81cf08152f39bad973947b320a21edaa6ae38a7c4cb`. [Snapshot distribution](https://github.com/astropy/astropy-iers-data/tree/main/astropy_iers_data/data) · [USNO column definitions](https://maia.usno.navy.mil/ser7/readme.finals2000A)

The excerpts cover the historical celestial pole flag change, a positive leap second, forecast transitions, missing offsets, and the end of Bulletin B coverage. Run `dev/earth_orientation_series_reference.py` with PyERFA to regenerate the rational interpolation and terrestrial position reference.
