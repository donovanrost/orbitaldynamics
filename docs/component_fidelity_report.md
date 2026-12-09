# Component fidelity report

Coverage includes facts present in each pinned component record. Each binding selects point values for one model variant. See the JSON report for exact pins and source locations.

## example.battery · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `battery_sheet` matches its cited SHA-256.

### ideal_energy_balance_v1

Binding `example.battery_binding`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `capacity_wh` — 48 Wh from `nominal_energy` (value).
- `charge_efficiency` — No fact selected.
- `discharge_efficiency` — No fact selected.

#### Recorded facts

- `mass` (quantity) — unused, matches mass. Transcribed from `battery_sheet`. No conditions recorded.
- `nominal_energy` (quantity) — selected, selected by capacity_wh. Derived. Multiply rated charge in A.h by nominal pack voltage in V. No conditions recorded.
- `nominal_voltage` (quantity) — ancestor, input to capacity_wh. Transcribed from `battery_sheet`. No conditions recorded.
- `rated_charge` (quantity) — ancestor, input to capacity_wh. Transcribed from `battery_sheet`. No conditions recorded.

#### Effects outside the model

- Capacity and efficiencies are constant with temperature. No matching fact in this record.
- Capacity does not fade with age or cycles. No matching fact in this record.
- The energy balance has no terminal voltage state. No matching fact in this record.
- Capacity does not vary with discharge rate. No matching fact in this record.
- Stored energy has no passive self-discharge term. No matching fact in this record.

#### Other out-of-scope properties

- Part mass does not enter this model. Matching facts: mass.

## example.mirror · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `mirror_sheet` matches its cited SHA-256.

### flat_mirror_illumination.v1

Binding `example.mirror_binding`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `mirror_area_m2` — 400 m2 from `mirror_area_m2` (value).
- `mirror_max_dimension_m` — 20 m from `mirror_max_dimension_m` (value).
- `reflectivity` — 0.9 (dimensionless) from `reflectivity` (value).

#### Recorded facts

- `mirror_area_m2` (quantity) — selected, selected by mirror_area_m2. Transcribed from `mirror_sheet`. No conditions recorded.
- `mirror_max_dimension_m` (quantity) — selected, selected by mirror_max_dimension_m. Transcribed from `mirror_sheet`. No conditions recorded.
- `reflectivity` (quantity) — selected, selected by reflectivity. Transcribed from `mirror_sheet`. No conditions recorded.

#### Effects outside the model

- Ideal flat specular reflection omits surface figure and scatter. No matching fact in this record.
- Reflectivity is independent of wavelength and incidence angle. No matching fact in this record.
- Reflectivity is constant over time. No matching fact in this record.
- The geometric footprint omits aperture diffraction. No matching fact in this record.

#### Other out-of-scope properties

- Part mass does not enter this model. No matching fact in this record.

## example.panel · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `panel_sheet` matches its cited SHA-256.

### body_fixed_solar_array_v1

Binding `example.panel_binding`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `area_m2` — 2 m2 from `area_m2` (value).
- `efficiency` — 0.3 (dimensionless) from `efficiency` (value).

#### Recorded facts

- `area_m2` (quantity) — selected, selected by area_m2. Transcribed from `panel_sheet`. No conditions recorded.
- `efficiency` (quantity) — selected, selected by efficiency. Transcribed from `panel_sheet`. No conditions recorded.

#### Effects outside the model

- Panel efficiency is constant with temperature. No matching fact in this record.
- Panel characteristics do not vary with age. No matching fact in this record.
- The power calculation omits current-voltage curves and maximum power point tracking. No matching fact in this record.

#### Other out-of-scope properties

- Part mass does not enter this model. No matching fact in this record.

## example.reaction_wheel · revision 2

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `reaction_wheel_sheet` matches its cited SHA-256.

### orthogonal_three_wheel_momentum.v1

Binding `example.wheel_binding`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `max_motor_torque_nm` — 0.02 N.m from `motor_torque` (value).
- `momentum_capacity_nms` — 0.2 N.m.s from `momentum_capacity` (value).

#### Recorded facts

- `bidirectional` (boolean) — ancestor, input to max_motor_torque_nm. Assumed. The example assumes symmetric drive capability. The source shows positive speeds only. No conditions recorded.
- `max_speed` (quantity) — unused, matches speed. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `momentum_capacity` (quantity) — selected, selected by momentum_capacity_nms. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `motor_torque` (quantity) — selected, selected by max_motor_torque_nm, matches torque_speed. Derived. Minimum of the digitized samples under assumed piecewise-linear interpolation and symmetric drive over the sampled speed range. No conditions recorded.
- `torque_speed` (curve) — ancestor, input to max_motor_torque_nm, matches torque_speed. Digitized from `reaction_wheel_sheet`. No conditions recorded.

#### Effects outside the model

- Momentum is checked directly, without rotor speed conversion or a separate speed limit. Matching facts: max_speed.
- Bearing friction is omitted. No matching fact in this record.
- Imbalance and wheel-induced jitter are omitted. No matching fact in this record.
- Motor power consumption is omitted. No matching fact in this record.
- The torque limit is constant throughout the speed range. Matching facts: motor_torque, torque_speed.

#### Other out-of-scope properties

- Part mass does not enter this model. No matching fact in this record.

## example.transceiver · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `transceiver_sheet` matches its cited SHA-256.

No bound model. All recorded facts are unbound.

- `frequency` (quantity) — unbound. Transcribed from `transceiver_sheet`. No conditions recorded.
- `modulation` (text) — unbound. Transcribed from `transceiver_sheet`. No conditions recorded.
- `output_ambient` (quantity) — unbound. Transcribed from `transceiver_sheet`. Recorded conditions: temperature 25 Cel.
- `output_hot` (quantity) — unbound. Transcribed from `transceiver_sheet`. Recorded conditions: temperature 60 Cel.
