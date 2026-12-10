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

## example.battery · revision 2

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `battery_sheet` matches its cited SHA-256, `battery_terminal_sheet` matches its cited SHA-256.

### rate_limited_energy_balance_v2

Binding `example.battery_binding`, revision 2. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `capacity_wh` — 48 Wh from `nominal_energy` (value).
- `cell_charge_efficiency` — No fact selected.
- `cell_discharge_efficiency` — No fact selected.
- `max_charge_terminal_w` — 24 W from `max_charge_terminal_w` (value).
- `max_discharge_terminal_w` — 48 W from `max_discharge_terminal_w` (value).

#### Recorded facts

- `charge_current` (quantity) — ancestor, input to max_charge_terminal_w. Transcribed from `battery_terminal_sheet`. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C..
- `discharge_current` (quantity) — ancestor, input to max_discharge_terminal_w. Transcribed from `battery_terminal_sheet`. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C..
- `mass` (quantity) — unused, matches mass. Transcribed from `battery_sheet`. No conditions recorded.
- `max_charge_terminal_w` (quantity) — selected, selected by max_charge_terminal_w. Derived. Multiply the continuous current by the terminal voltage at its rated operating point. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C..
- `max_discharge_terminal_w` (quantity) — selected, selected by max_discharge_terminal_w. Derived. Multiply the continuous current by the terminal voltage at its rated operating point. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C..
- `nominal_energy` (quantity) — selected, selected by capacity_wh. Derived. Multiply rated charge in A.h by nominal pack voltage in V. No conditions recorded.
- `nominal_voltage` (quantity) — ancestor, input to capacity_wh. Transcribed from `battery_sheet`. No conditions recorded.
- `rated_charge` (quantity) — ancestor, input to capacity_wh. Transcribed from `battery_sheet`. No conditions recorded.
- `rating_voltage` (quantity) — ancestor, input to max_charge_terminal_w, max_discharge_terminal_w. Transcribed from `battery_terminal_sheet`. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C..

#### Effects outside the model

- Capacity and efficiencies are constant with temperature. No matching fact in this record.
- Capacity does not fade with age or cycles. No matching fact in this record.
- The energy balance has no terminal voltage state. No matching fact in this record.
- Capacity does not vary with discharge rate. No matching fact in this record.
- Stored energy has no passive self-discharge term. No matching fact in this record.
- Continuous terminal ratings are constant with temperature, state of charge, pulse duration and voltage sag. No matching fact in this record.

#### Other out-of-scope properties

- Part mass does not enter this model. Matching facts: mass.

## example.conditioner · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `conditioner_sheet` matches its cited SHA-256.

### constant_conversion_v1

Binding `example.conditioner_binding`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `array_conversion_efficiency` — 0.9 (dimensionless) from `array_conversion_efficiency` (value).
- `charge_regulator_efficiency` — 0.8 (dimensionless) from `charge_regulator_efficiency` (value).
- `discharge_regulator_efficiency` — 0.75 (dimensionless) from `discharge_regulator_efficiency` (value).
- `max_array_input_w` — 160 W from `max_array_input_w` (value).

#### Recorded facts

- `array_conversion_efficiency` (quantity) — selected, selected by array_conversion_efficiency, matches operating_point. Transcribed from `conditioner_sheet`. Recorded conditions: operating_point Nominal input voltages at 25 °C..
- `charge_regulator_efficiency` (quantity) — selected, selected by charge_regulator_efficiency, matches operating_point. Transcribed from `conditioner_sheet`. Recorded conditions: operating_point Nominal input voltages at 25 °C..
- `discharge_regulator_efficiency` (quantity) — selected, selected by discharge_regulator_efficiency, matches operating_point. Transcribed from `conditioner_sheet`. Recorded conditions: operating_point Nominal input voltages at 25 °C..
- `max_array_input_w` (quantity) — selected, selected by max_array_input_w, matches operating_point. Transcribed from `conditioner_sheet`. Recorded conditions: operating_point Nominal input voltages at 25 °C..

#### Effects outside the model

- Constant conversion at the specified operating point. No I–V tracking, operating-point capture, per-channel limits or load-dependent efficiency. Matching facts: array_conversion_efficiency, charge_regulator_efficiency, discharge_regulator_efficiency, max_array_input_w.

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
- The torque limit is constant throughout the speed range. Optional slew timing uses this limit and momentum capacity for a nominal zero-total-momentum eigenaxis maneuver. Its duration is an upper bound on the fastest unconstrained reorientation under those assumptions. Matching facts: motor_torque, torque_speed.

#### Other out-of-scope properties

- Part mass does not enter this model. No matching fact in this record.

## example.recorder · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `recorder_sheet` matches its cited SHA-256.

### fluid_recorder_v1

Binding `example.recorder_binding`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `max_read_bit_s` — 80000000 bit/s from `max_read_bit_s` (value).
- `max_write_bit_s` — 40000000 bit/s from `max_write_bit_s` (value).
- `usable_capacity_bit` — 8000000000 bit from `usable_capacity_bit` (value).

#### Recorded facts

- `max_read_bit_s` (quantity) — selected, selected by max_read_bit_s. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C..
- `max_write_bit_s` (quantity) — selected, selected by max_write_bit_s. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C..
- `usable_capacity_bit` (quantity) — selected, selected by usable_capacity_bit. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C..

#### Effects outside the model

- The recorder tracks aggregate volume. The derived data budget attributes playback by FIFO and rejects incoming overflow. No matching fact in this record.
- Read and write limits are independent. Compression is upstream and usable capacity stays fixed. No matching fact in this record.

## example.transceiver · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `transceiver_sheet` matches its cited SHA-256.

No bound model. All recorded facts are unbound.

- `frequency` (quantity) — unbound. Transcribed from `transceiver_sheet`. No conditions recorded.
- `modulation` (text) — unbound. Transcribed from `transceiver_sheet`. No conditions recorded.
- `output_ambient` (quantity) — unbound. Transcribed from `transceiver_sheet`. Recorded conditions: temperature 25 Cel.
- `output_hot` (quantity) — unbound. Transcribed from `transceiver_sheet`. Recorded conditions: temperature 60 Cel.
