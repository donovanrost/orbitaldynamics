# Model validation evidence

Report status **pass**. The [JSON report](../packages/orbital_fixtures/study_results/model_validation_report.json) contains each model’s declared regime and the source cases, policies and residuals.

| Model | Sample scope | Declared level | Evidence | Isolated external | Composite external | Curated checks | Input warnings | Input failures |
|---|---|---|---|---:|---:|---:|---:|---:|
| `conjunction.collision_probability_2d` | — | validated | pass | 2 | 0 | 0 | 0 | 0 |
| `conjunction.max_probability_scaling` | — | validated | pass | 1 | 0 | 0 | 0 | 0 |
| `conjunction.pc2d_offset_variation` | — | validated | pass | 1 | 0 | 0 | 0 | 0 |
| `conjunction.pc3d` | — | validated | pass | 2 | 0 | 0 | 0 | 0 |
| `environment.earth_rotation.cio` | — | analysis | pass | 0 | 5 | 0 | 0 | 0 |
| `environment.earth_rotation.cio.reference_samples` | 2 exact configurations | validated | pass | 3 | 0 | 0 | 0 | 0 |
| `environment.earth_rotation.teme` | — | validated | pass | 2 | 6 | 0 | 0 | 0 |
| `environment.frames.equinox` | — | validated | pass | 2 | 0 | 0 | 0 | 0 |
| `event.access_windows` | — | analysis | pass | 0 | 0 | 7 | 0 | 0 |
| `event.access_windows.bracketed_bisection` | — | analysis | pass | 0 | 1 | 0 | 0 | 0 |
| `event.eclipses` | — | analysis | pass | 0 | 1 | 8 | 0 | 0 |
| `event.eclipses.conical` | — | analysis | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `event.ground_track_crossings` | — | analysis | pass | 0 | 0 | 5 | 0 | 0 |
| `event.target_visibility` | — | analysis | pass | 0 | 0 | 8 | 0 | 0 |
| `force_model.atmospheric_drag` | — | educational | pass | 0 | 0 | 11 | 0 | 0 |
| `geometry.wgs84_station` | — | analysis | pass | 1 | 1 | 0 | 0 | 0 |
| `integrator.dop853` | — | analysis | pass | 1 | 0 | 0 | 0 | 0 |
| `integrator.variational` | — | analysis | pass | 56 | 0 | 0 | 0 | 0 |
| `orbit_data.ccsds_oem_kvn` | — | artifact_contract | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `orbit_data.ccsds_opm_kvn` | — | artifact_contract | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `orbit_data.simple_json` | — | artifact_contract | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `orbit_data.tle_metadata` | — | artifact_contract | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `propagator.j2` | — | educational | pass | 1 | 2 | 4 | 0 | 0 |
| `propagator.j2_drag` | — | educational | pass | 0 | 1 | 13 | 0 | 0 |
| `propagator.j2_drag.orekit_envelope` | 8 exact configurations | validated | pass | 8 | 0 | 0 | 0 | 0 |
| `propagator.sgp4` | — | validated | pass | 32 | 6 | 0 | 0 | 0 |
| `propagator.two_body` | — | educational | pass | 0 | 0 | 4 | 0 | 0 |
| `propagator.two_body_drag` | — | educational | pass | 0 | 0 | 10 | 0 | 0 |
| `propagator.two_body_nx` | — | educational | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `time.scales` | — | validated | pass | 2 | 0 | 0 | 0 | 0 |

Each comparison covers only its declared configuration and sampled regime. Coverage of the model's declared regime requires human review. Numerical agreement is not certification.
