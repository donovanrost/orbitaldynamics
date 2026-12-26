# Model validation evidence

Report status **pass**. The [JSON report](../packages/orbital_fixtures/study_results/model_validation_report.json) contains each model’s declared regime and the source cases, policies and residuals.

| Model | Sample scope | Declared level | Evidence | Isolated external | Composite external | Curated checks | Input warnings | Input failures |
|---|---|---|---|---:|---:|---:|---:|---:|
| `conjunction.collision_probability_2d` | — | validated | pass | 2 | 0 | 0 | 0 | 0 |
| `conjunction.collision_probability_2d.pc_circle_sweep` | 1 sample region | validated | pass | 1 | 0 | 0 | 0 | 0 |
| `conjunction.encounter_duration` | 1 sample region | validated | pass | 1 | 0 | 0 | 0 | 0 |
| `conjunction.max_probability_scaling` | — | validated | pass | 1 | 0 | 0 | 0 | 0 |
| `conjunction.pc2d_offset_variation` | — | validated | pass | 1 | 0 | 0 | 0 | 0 |
| `conjunction.pc3d` | — | validated | pass | 2 | 0 | 0 | 0 | 0 |
| `environment.earth_rotation.cio` | — | analysis | pass | 0 | 5 | 0 | 0 | 0 |
| `environment.earth_rotation.cio.reference_samples` | 2 sample regions | validated | pass | 3 | 0 | 0 | 0 | 0 |
| `environment.earth_rotation.teme` | — | validated | pass | 2 | 6 | 0 | 0 | 0 |
| `environment.frames.equinox` | — | validated | pass | 2 | 0 | 0 | 0 | 0 |
| `event.access_windows` | — | analysis | pass | 0 | 0 | 7 | 0 | 0 |
| `event.access_windows.bracketed_bisection` | — | analysis | pass | 0 | 1 | 0 | 0 | 0 |
| `event.eclipses` | — | analysis | pass | 0 | 1 | 8 | 0 | 0 |
| `event.eclipses.conical` | — | analysis | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `event.ground_track_crossings` | — | analysis | pass | 0 | 0 | 5 | 0 | 0 |
| `event.target_visibility` | — | analysis | pass | 0 | 0 | 8 | 0 | 0 |
| `force_model.atmospheric_drag` | — | educational | pass | 0 | 0 | 11 | 0 | 0 |
| `geometry.geodetic_conversion` | 21 sample regions | validated | pass | 22 | 0 | 0 | 0 | 0 |
| `geometry.wgs84_station` | — | analysis | pass | 1 | 1 | 0 | 0 | 0 |
| `integrator.dop853` | — | analysis | pass | 1 | 0 | 0 | 0 | 0 |
| `integrator.variational` | — | analysis | pass | 56 | 0 | 0 | 0 | 0 |
| `mission_analysis.model.illumination.flat_mirror_illumination.v1` | — | analysis | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `mission_analysis.resource.battery.equivalent_circuit_v1` | — | analysis | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `mission_analysis.resource.battery.ideal_energy_balance_v1` | — | analysis | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `mission_analysis.resource.battery.rate_limited_energy_balance_v2` | — | analysis | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `mission_analysis.resource.reaction_wheels.wheel_array_momentum.v2` | — | analysis | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `mission_analysis.resource_generation.solar_array.body_fixed_solar_array_v1` | — | analysis | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `mission_analysis.resource_generation.solar_array.electrical_solar_array_v1` | — | analysis | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `mission_analysis.resource_generation.solar_array.rated_assembly_v2` | — | analysis | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `mission_analysis.resource_generation.solar_array.rated_cell_v2` | — | analysis | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `mission_analysis.solar_array_drive.solar_array_drive_v1` | — | analysis | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `orbit_data.ccsds_oem_kvn` | — | artifact_contract | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `orbit_data.ccsds_opm_kvn` | — | artifact_contract | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `orbit_data.simple_json` | — | artifact_contract | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `orbit_data.tle_metadata` | — | artifact_contract | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `propagator.j2` | — | educational | pass | 1 | 2 | 4 | 0 | 0 |
| `propagator.j2_drag` | — | educational | pass | 0 | 1 | 13 | 0 | 0 |
| `propagator.j2_drag.orekit_envelope` | 8 sample regions | validated | pass | 8 | 0 | 0 | 0 | 0 |
| `propagator.sgp4` | — | validated | pass | 32 | 6 | 0 | 0 | 0 |
| `propagator.two_body` | — | educational | pass | 0 | 0 | 4 | 0 | 0 |
| `propagator.two_body_drag` | — | educational | pass | 0 | 0 | 10 | 0 | 0 |
| `propagator.two_body_nx` | — | educational | no_evidence | 0 | 0 | 0 | 0 | 0 |
| `time.scales` | — | validated | pass | 2 | 0 | 0 | 0 | 0 |

Each comparison covers only its declared configuration and sampled regime. Coverage of the model's declared regime requires human review. Numerical agreement is not certification.

## `conjunction.collision_probability_2d.pc_circle_sweep`

Omitron 1, seven PcCircle radii and Test07 covariance remediation.

### `cara.pc_circle_sweep`

`npd_km` 0.052840000000000005, `omitron_km` [0.02], `sweep_km` [0.0,0.01,0.1,1.0,3.0,10.0,30.0]

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `combined_npd` | 1 | — | exact | pass |
| `pc.*.relative` | 7 | 1.3453956171360915e-8 | 2.0e-8 | pass |
| `remediated` | 1 | — | exact | pass |
| `remediated_probability` | 1 | — | exact | pass |
| `zero_radius` | 1 | — | exact | pass |

### Reference probability spread

The sweep has dispersions of 18.6 m and 123 km. These reference differences are informational. The independent integral grades the model. Relative spread is undefined at zero.

| Case | Radius (km) | Published PcCircle | Independent integral | Relative spread |
|---|---:|---:|---:|---:|
| Omitron 1 | 0.02 | 2.706023476569787e-5 | 2.706023527356621e-5 | 1.876806809963938e-8 |
| Sweep | 0.0 | 0.0 | 0.0 | — |
| Sweep | 0.01 | 2.514939701718358e-15 | 2.514939727612408e-15 | 1.0296091867978419e-8 |
| Sweep | 0.1 | 1.232312816404174e-5 | 1.2323128266357451e-5 | 8.302738385701502e-9 |
| Sweep | 1.0 | 0.006343318773183237 | 0.006342623496415666 | 1.0961974456846768e-4 |
| Sweep | 3.0 | 0.01917884657463699 | 0.019173556527982662 | 2.7590325491289036e-4 |
| Sweep | 10.0 | 0.06389821634646267 | 0.06390515255796594 | 1.0853915882569343e-4 |
| Sweep | 30.0 | 0.1900663422510684 | 0.190100862079102 | 1.8158690947578382e-4 |

## `conjunction.encounter_duration`

Two LinearConjDuration vectors and all 84 offset variation cases.

### `cara.linear_conj_duration`

`defined_widths` 82, `endpoint_radii_km` [0.02,0.052840000000000005], `gamma` 1.0e-16, `variation_cases` 84

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `duration.*.end_relative` | 2 | 1.3700152123874432e-13 | 5.0e-8 | pass |
| `duration.*.start_relative` | 2 | 2.5979218776228663e-13 | 5.0e-8 | pass |
| `window.*.relative` | 82 | 1.1900969099087888e-10 | 4.0e-10 | pass |
| `window.*.undefined` | 2 | — | exact | pass |

## `environment.earth_rotation.cio.reference_samples`

Isolated CIO transform to ITRF for one PyERFA GCRF state and 25 Orekit EME2000 states at 300 s cadence on 2024-04-12, given the specified EOP.

### `frames.environment.earth_rotation.cio`

`dx_mas` 0.22, `dy_mas` -0.14, `gcrf_position_km` [6822.17,-931.65,1321.57], `gcrf_velocity_km_s` [1.07,6.55,-2.84], `lod_s` 0.0013, `ut1_utc_s` 0.317, `utc_j2000_s` 8.0e8, `xp_arcsec` 0.15, `yp_arcsec` -0.27

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `itrf.position_km` | 1 | 1.463467130489202e-10 | 2.0e-8 | pass |
| `itrf.velocity_km_s` | 1 | 2.76018224481837e-12 | 2.0e-11 | pass |

## `geometry.geodetic_conversion`

Seven sampled ellipsoids. Each region is ordered by height, then latitude. Row i uses longitudes_deg[i mod 7], starting at i = 0.

### `geodetic.custom.distant`

`a_km` 6378.136, `band` "distant", `f` 0.0033528, `heights_km` [384400,100000000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "custom"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 46 | 3.7987391513924446e-8 | 8.0e-8 | pass |
| `grid.*.height_km` | 46 | 1.4901161193847656e-8 | 6.0e-8 | pass |
| `grid.*.latitude_rad` | 46 | 1.1102230246251565e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 42 | 4.440892098500626e-16 | 2.0e-15 | pass |

### `geodetic.custom.interior`

`a_km` 6378.136, `band` "interior", `f` 0.0033528, `heights_km` [-6272.084084877761,-6200,-1000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "custom"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 69 | 1.541714344578349e-12 | 4.0e-12 | pass |
| `grid.*.height_km` | 69 | 1.1368683772161603e-12 | 4.0e-12 | pass |
| `grid.*.latitude_rad` | 69 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 63 | 4.440892098500626e-16 | 2.0e-15 | pass |

### `geodetic.custom.orbit`

`a_km` 6378.136, `band` "orbit", `f` 0.0033528, `heights_km` [-100,-1,0,1,100,500,2000,20000,35786], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "custom"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 207 | 1.2311433858524007e-11 | 3.0e-11 | pass |
| `grid.*.height_km` | 207 | 7.275957614183426e-12 | 2.0e-11 | pass |
| `grid.*.latitude_rad` | 207 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 189 | 4.440892098500626e-16 | 2.0e-15 | pass |

### `geodetic.flat.distant`

`a_km` 6378.137, `band` "distant", `f` 0.3, `heights_km` [384400,100000000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "flat"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 46 | 2.7873071220392726e-8 | 8.0e-8 | pass |
| `grid.*.height_km` | 46 | 1.4901161193847656e-8 | 6.0e-8 | pass |
| `grid.*.latitude_rad` | 46 | 1.1102230246251565e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 42 | 4.440892098500626e-16 | 2.0e-15 | pass |

### `geodetic.flat.interior`

`a_km` 6378.137, `band` "interior", `f` 0.3, `heights_km` [-3094.034258699999,-3031.5285160999993,-1000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "flat"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 69 | 1.418131353651658e-12 | 4.0e-12 | pass |
| `grid.*.height_km` | 69 | 1.3642420526593924e-12 | 4.0e-12 | pass |
| `grid.*.latitude_rad` | 69 | 7.216449660063518e-16 | 3.0e-15 | pass |
| `grid.*.longitude_rad` | 63 | 4.440892098500626e-16 | 2.0e-15 | pass |

### `geodetic.flat.orbit`

`a_km` 6378.137, `band` "orbit", `f` 0.3, `heights_km` [-100,-1,0,1,100,500,2000,20000,35786], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "flat"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 207 | 1.2311434208364607e-11 | 3.0e-11 | pass |
| `grid.*.height_km` | 207 | 7.275957614183426e-12 | 2.0e-11 | pass |
| `grid.*.latitude_rad` | 207 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 189 | 4.440892098500626e-16 | 2.0e-15 | pass |

### `geodetic.grs80.distant`

`a_km` 6378.137, `band` "distant", `f` 0.003352810681182319, `heights_km` [384400,100000000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "grs80"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 46 | 2.7873071220392726e-8 | 8.0e-8 | pass |
| `grid.*.height_km` | 46 | 2.9802322387695312e-8 | 6.0e-8 | pass |
| `grid.*.latitude_rad` | 46 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 42 | 4.440892098500626e-16 | 2.0e-15 | pass |
| `grid.*.pyerfa_km` | 46 | 2.9802322387695312e-8 | 8.0e-8 | pass |

### `geodetic.grs80.interior`

`a_km` 6378.137, `band` "interior", `f` 0.003352810681182319, `heights_km` [-6272.0849338130365,-6200,-1000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "grs80"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 69 | 1.2667684555402875e-12 | 4.0e-12 | pass |
| `grid.*.height_km` | 69 | 1.8189894035458565e-12 | 4.0e-12 | pass |
| `grid.*.latitude_rad` | 69 | 1.1102230246251565e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 63 | 4.440892098500626e-16 | 2.0e-15 | pass |
| `grid.*.pyerfa_km` | 69 | 1.2862197421537486e-12 | 4.0e-12 | pass |

### `geodetic.grs80.orbit`

`a_km` 6378.137, `band` "orbit", `f` 0.003352810681182319, `heights_km` [-100,-1,0,1,100,500,2000,20000,35786], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "grs80"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 207 | 1.2311434208364607e-11 | 3.0e-11 | pass |
| `grid.*.height_km` | 207 | 7.275957614183426e-12 | 2.0e-11 | pass |
| `grid.*.latitude_rad` | 207 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 189 | 4.440892098500626e-16 | 2.0e-15 | pass |
| `grid.*.pyerfa_km` | 207 | 7.499885442698834e-12 | 3.0e-11 | pass |

### `geodetic.oblate.distant`

`a_km` 71492.0, `band` "distant", `f` 0.0649, `heights_km` [384400,100000000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "oblate"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 46 | 2.7886033783882485e-8 | 8.0e-8 | pass |
| `grid.*.height_km` | 46 | 2.9802322387695312e-8 | 6.0e-8 | pass |
| `grid.*.latitude_rad` | 46 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 42 | 4.440892098500626e-16 | 2.0e-15 | pass |

### `geodetic.oblate.interior`

`a_km` 71492.0, `band` "interior", `f` 0.0649, `heights_km` [-61888.32878473081,-6200,-1000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "oblate"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 69 | 2.1706854376473082e-11 | 6.0e-11 | pass |
| `grid.*.height_km` | 69 | 1.5120349416974932e-11 | 5.0e-11 | pass |
| `grid.*.latitude_rad` | 69 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 63 | 4.440892098500626e-16 | 2.0e-15 | pass |

### `geodetic.oblate.orbit`

`a_km` 71492.0, `band` "orbit", `f` 0.0649, `heights_km` [-100,-1,0,1,100,500,2000,20000,35786], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "oblate"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 207 | 2.7512495636969668e-11 | 8.0e-11 | pass |
| `grid.*.height_km` | 207 | 2.90754087473033e-11 | 9.0e-11 | pass |
| `grid.*.latitude_rad` | 207 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 189 | 4.440892098500626e-16 | 2.0e-15 | pass |

### `geodetic.sphere.distant`

`a_km` 6371.0, `band` "distant", `f` 0.0, `heights_km` [384400,100000000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "sphere"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 46 | 2.787306971919306e-8 | 8.0e-8 | pass |
| `grid.*.height_km` | 46 | 1.4901161193847656e-8 | 6.0e-8 | pass |
| `grid.*.latitude_rad` | 46 | 1.1102230246251565e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 42 | 4.440892098500626e-16 | 2.0e-15 | pass |

### `geodetic.sphere.interior`

`a_km` 6371.0, `band` "interior", `f` 0.0, `heights_km` [-6307.29,-6200,-1000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "sphere"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 69 | 1.4947609733663408e-12 | 4.0e-12 | pass |
| `grid.*.height_km` | 69 | 7.958078640513122e-13 | 4.0e-12 | pass |
| `grid.*.latitude_rad` | 69 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 63 | 4.440892098500626e-16 | 2.0e-15 | pass |

### `geodetic.sphere.orbit`

`a_km` 6371.0, `band` "orbit", `f` 0.0, `heights_km` [-100,-1,0,1,100,500,2000,20000,35786], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "sphere"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 207 | 1.2310078091364461e-11 | 3.0e-11 | pass |
| `grid.*.height_km` | 207 | 7.275957614183426e-12 | 2.0e-11 | pass |
| `grid.*.latitude_rad` | 207 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 189 | 4.440892098500626e-16 | 2.0e-15 | pass |

### `geodetic.wgs72.distant`

`a_km` 6378.135, `band` "distant", `f` 0.003352779454167505, `heights_km` [384400,100000000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "wgs72"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 46 | 2.7873071220392726e-8 | 8.0e-8 | pass |
| `grid.*.height_km` | 46 | 2.9802322387695312e-8 | 6.0e-8 | pass |
| `grid.*.latitude_rad` | 46 | 1.1102230246251565e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 42 | 4.440892098500626e-16 | 2.0e-15 | pass |
| `grid.*.pyerfa_km` | 46 | 1.490116119384766e-8 | 6.0e-8 | pass |

### `geodetic.wgs72.interior`

`a_km` 6378.135, `band` "interior", `f` 0.003352779454167505, `heights_km` [-6272.083360102542,-6200,-1000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "wgs72"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 69 | 1.266767981201837e-12 | 4.0e-12 | pass |
| `grid.*.height_km` | 69 | 1.0231815394945443e-12 | 4.0e-12 | pass |
| `grid.*.latitude_rad` | 69 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 63 | 4.440892098500626e-16 | 2.0e-15 | pass |
| `grid.*.pyerfa_km` | 69 | 1.2912342630898533e-12 | 4.0e-12 | pass |

### `geodetic.wgs72.orbit`

`a_km` 6378.135, `band` "orbit", `f` 0.003352779454167505, `heights_km` [-100,-1,0,1,100,500,2000,20000,35786], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "wgs72"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 207 | 1.2311433771063858e-11 | 3.0e-11 | pass |
| `grid.*.height_km` | 207 | 7.275957614183426e-12 | 2.0e-11 | pass |
| `grid.*.latitude_rad` | 207 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 189 | 4.440892098500626e-16 | 2.0e-15 | pass |
| `grid.*.pyerfa_km` | 207 | 7.71731845292249e-12 | 3.0e-11 | pass |

### `geodetic.wgs84.distant`

`a_km` 6378.137, `band` "distant", `f` 0.0033528106647474805, `heights_km` [384400,100000000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "wgs84"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 46 | 2.7873071220392726e-8 | 8.0e-8 | pass |
| `grid.*.height_km` | 46 | 2.9802322387695312e-8 | 6.0e-8 | pass |
| `grid.*.latitude_rad` | 46 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 42 | 4.440892098500626e-16 | 2.0e-15 | pass |
| `grid.*.pyerfa_km` | 46 | 2.1073424255447017e-8 | 8.0e-8 | pass |

### `geodetic.wgs84.interior`

`a_km` 6378.137, `band` "interior", `f` 0.0033528106647474805, `heights_km` [-6272.084934019892,-6200,-1000], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "wgs84"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 69 | 1.4966280318879478e-12 | 4.0e-12 | pass |
| `grid.*.height_km` | 69 | 1.5916157281026244e-12 | 4.0e-12 | pass |
| `grid.*.latitude_rad` | 69 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 63 | 4.440892098500626e-16 | 2.0e-15 | pass |
| `grid.*.pyerfa_km` | 69 | 1.520564038624036e-12 | 4.0e-12 | pass |

### `geodetic.wgs84.orbit`

`a_km` 6378.137, `band` "orbit", `f` 0.0033528106647474805, `heights_km` [-100,-1,0,1,100,500,2000,20000,35786], `latitudes_deg` [-90,-89.999999999,-89.999999,-89.9,-75,-60,-45,-30,-15,-1.0e-6,-1.0e-12,0,1.0e-12,1.0e-6,15,30,45,60,75,89.9,89.999999,89.999999999,90], `longitudes_deg` [-180,-179.999999,-73.25,0,37,179.999999,180], `shape` "wgs84"

| Residual | Count | Max error | Tolerance | Status |
|---|---:|---:|---:|---|
| `grid.*.cartesian_km` | 207 | 1.2311434208364607e-11 | 3.0e-11 | pass |
| `grid.*.height_km` | 207 | 7.275957614183426e-12 | 2.0e-11 | pass |
| `grid.*.latitude_rad` | 207 | 2.220446049250313e-16 | 9.0e-16 | pass |
| `grid.*.longitude_rad` | 189 | 4.440892098500626e-16 | 2.0e-15 | pass |
| `grid.*.pyerfa_km` | 207 | 8.134767913360665e-12 | 3.0e-11 | pass |
