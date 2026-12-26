# Component fidelity report

Coverage includes facts present in each pinned component record. Each binding selects point values for one model variant. See the JSON report for exact pins and source locations.

## example.battery · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `battery_sheet` matches its cited SHA-256.

### ideal_energy_balance_v1

Binding `example.battery_binding`, revision 1. Validation evidence: mission_analysis.resource.battery.ideal_energy_balance_v1.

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

- Heat storage and temperature limits belong to a separate thermal resource. No matching fact in this record.
- Capacity and efficiencies are constant with temperature. No matching fact in this record.
- Capacity does not fade with age or cycles. No matching fact in this record.
- The energy balance has no terminal voltage state. No matching fact in this record.
- Capacity does not vary with discharge rate. No matching fact in this record.
- Stored energy has no passive self-discharge term. No matching fact in this record.

#### Other out-of-scope properties

- Part mass does not enter this model. Matching facts: mass.

### point_mass_v1

Binding `example.battery_mass`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 0.95 kg from `mass` (value). Range or tolerance is unused.

#### Recorded facts

- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `battery_sheet`. No conditions recorded.
- `nominal_energy` (quantity) — unused, matches non_mass_properties. Derived. Multiply rated charge in A.h by nominal pack voltage in V. No conditions recorded.
- `nominal_voltage` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_sheet`. No conditions recorded.
- `rated_charge` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_sheet`. No conditions recorded.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: nominal_energy, nominal_voltage, rated_charge.

## example.battery · revision 2

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `battery_sheet` matches its cited SHA-256, `battery_terminal_sheet` matches its cited SHA-256.

### rate_limited_energy_balance_v2

Binding `example.battery_binding`, revision 2. Validation evidence: mission_analysis.resource.battery.rate_limited_energy_balance_v2.

Binding layer `builtin` (public).

#### Binding parameters

- `capacity_wh` — 48 Wh from `nominal_energy` (value).
- `cell_charge_efficiency` — No fact selected.
- `cell_discharge_efficiency` — No fact selected.
- `max_charge_terminal_w` — 24 W from `max_charge_terminal_w` (value).
- `max_discharge_terminal_w` — 48 W from `max_discharge_terminal_w` (value).

#### Recorded facts

- `charge_current` (quantity) — ancestor, input to max_charge_terminal_w, matches temperature, terminal_rating_variation. Transcribed from `battery_terminal_sheet`. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C., temperature 25 Cel.
- `discharge_current` (quantity) — ancestor, input to max_discharge_terminal_w, matches temperature, terminal_rating_variation. Transcribed from `battery_terminal_sheet`. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C., temperature 25 Cel.
- `mass` (quantity) — unused, matches mass. Transcribed from `battery_sheet`. No conditions recorded.
- `max_charge_terminal_w` (quantity) — selected, selected by max_charge_terminal_w, matches temperature, terminal_rating_variation. Derived. Multiply the continuous current by the terminal voltage at its rated operating point. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C., temperature 25 Cel.
- `max_discharge_terminal_w` (quantity) — selected, selected by max_discharge_terminal_w, matches temperature, terminal_rating_variation. Derived. Multiply the continuous current by the terminal voltage at its rated operating point. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C., temperature 25 Cel.
- `nominal_energy` (quantity) — selected, selected by capacity_wh. Derived. Multiply rated charge in A.h by nominal pack voltage in V. No conditions recorded.
- `nominal_voltage` (quantity) — ancestor, input to capacity_wh. Transcribed from `battery_sheet`. No conditions recorded.
- `rated_charge` (quantity) — ancestor, input to capacity_wh. Transcribed from `battery_sheet`. No conditions recorded.
- `rating_voltage` (quantity) — ancestor, input to max_charge_terminal_w, max_discharge_terminal_w, matches temperature, terminal_rating_variation. Transcribed from `battery_terminal_sheet`. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C., temperature 25 Cel.

#### Effects outside the model

- Heat storage and temperature limits belong to a separate thermal resource. No matching fact in this record.
- Capacity and efficiencies are constant with temperature. Matching facts: charge_current, discharge_current, max_charge_terminal_w, max_discharge_terminal_w, rating_voltage.
- Capacity does not fade with age or cycles. No matching fact in this record.
- The energy balance has no terminal voltage state. No matching fact in this record.
- Capacity does not vary with discharge rate. No matching fact in this record.
- Stored energy has no passive self-discharge term. No matching fact in this record.
- Continuous terminal ratings are constant with temperature, state of charge, pulse duration and voltage sag. Matching facts: charge_current, discharge_current, max_charge_terminal_w, max_discharge_terminal_w, rating_voltage.

#### Other out-of-scope properties

- Part mass does not enter this model. Matching facts: mass.

### point_mass_v1

Binding `example.battery_rated_mass`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 0.95 kg from `mass` (value). Range or tolerance is unused.

#### Recorded facts

- `charge_current` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_terminal_sheet`. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C., temperature 25 Cel.
- `discharge_current` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_terminal_sheet`. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C., temperature 25 Cel.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `battery_sheet`. No conditions recorded.
- `max_charge_terminal_w` (quantity) — unused, matches non_mass_properties. Derived. Multiply the continuous current by the terminal voltage at its rated operating point. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C., temperature 25 Cel.
- `max_discharge_terminal_w` (quantity) — unused, matches non_mass_properties. Derived. Multiply the continuous current by the terminal voltage at its rated operating point. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C., temperature 25 Cel.
- `nominal_energy` (quantity) — unused, matches non_mass_properties. Derived. Multiply rated charge in A.h by nominal pack voltage in V. No conditions recorded.
- `nominal_voltage` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_sheet`. No conditions recorded.
- `rated_charge` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_sheet`. No conditions recorded.
- `rating_voltage` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_terminal_sheet`. Recorded conditions: operating_point Continuous rating at 12 V pack-terminal voltage and 25 °C., temperature 25 Cel.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: charge_current, discharge_current, max_charge_terminal_w, max_discharge_terminal_w, nominal_energy, nominal_voltage, rated_charge, rating_voltage.

## example.battery · revision 3

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `battery_sheet` matches its cited SHA-256, `battery_thermal` matches its cited SHA-256.

### ideal_energy_balance_v1

Binding `example.battery_binding`, revision 3. Validation evidence: mission_analysis.resource.battery.ideal_energy_balance_v1.

Binding layer `builtin` (public).

#### Binding parameters

- `capacity_wh` — 48 Wh from `nominal_energy` (value).
- `charge_efficiency` — No fact selected.
- `discharge_efficiency` — No fact selected.

#### Recorded facts

- `heat_capacity_j_k` (quantity) — unused, matches thermal. Transcribed from `battery_thermal`. No conditions recorded.
- `mass` (quantity) — unused, matches mass. Transcribed from `battery_sheet`. No conditions recorded.
- `nominal_energy` (quantity) — selected, selected by capacity_wh. Derived. Multiply rated charge in A.h by nominal pack voltage in V. No conditions recorded.
- `nominal_voltage` (quantity) — ancestor, input to capacity_wh. Transcribed from `battery_sheet`. No conditions recorded.
- `operating_max_k` (quantity) — unused, matches thermal. Transcribed from `battery_thermal`. No conditions recorded.
- `operating_min_k` (quantity) — unused, matches thermal. Transcribed from `battery_thermal`. No conditions recorded.
- `rated_charge` (quantity) — ancestor, input to capacity_wh. Transcribed from `battery_sheet`. No conditions recorded.
- `survival_max_k` (quantity) — unused, matches thermal. Transcribed from `battery_thermal`. No conditions recorded.
- `survival_min_k` (quantity) — unused, matches thermal. Transcribed from `battery_thermal`. No conditions recorded.

#### Effects outside the model

- Heat storage and temperature limits belong to a separate thermal resource. Matching facts: heat_capacity_j_k, operating_max_k, operating_min_k, survival_max_k, survival_min_k.
- Capacity and efficiencies are constant with temperature. No matching fact in this record.
- Capacity does not fade with age or cycles. No matching fact in this record.
- The energy balance has no terminal voltage state. No matching fact in this record.
- Capacity does not vary with discharge rate. No matching fact in this record.
- Stored energy has no passive self-discharge term. No matching fact in this record.

#### Other out-of-scope properties

- Part mass does not enter this model. Matching facts: mass.

### point_mass_v1

Binding `example.battery_mass`, revision 3. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 0.95 kg from `mass` (value). Range or tolerance is unused.

#### Recorded facts

- `heat_capacity_j_k` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_thermal`. No conditions recorded.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `battery_sheet`. No conditions recorded.
- `nominal_energy` (quantity) — unused, matches non_mass_properties. Derived. Multiply rated charge in A.h by nominal pack voltage in V. No conditions recorded.
- `nominal_voltage` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_sheet`. No conditions recorded.
- `operating_max_k` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_thermal`. No conditions recorded.
- `operating_min_k` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_thermal`. No conditions recorded.
- `rated_charge` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_sheet`. No conditions recorded.
- `survival_max_k` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_thermal`. No conditions recorded.
- `survival_min_k` (quantity) — unused, matches non_mass_properties. Transcribed from `battery_thermal`. No conditions recorded.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: heat_capacity_j_k, nominal_energy, nominal_voltage, operating_max_k, operating_min_k, rated_charge, survival_max_k, survival_min_k.

### thermal_network_v1

Binding `example.battery_thermal`, revision 3. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `heat_capacity_j_k` — 850 J/K from `heat_capacity_j_k` (value).
- `operating_max_k` — 313 K from `operating_max_k` (value).
- `operating_min_k` — 273 K from `operating_min_k` (value).
- `survival_max_k` — 323 K from `survival_max_k` (value).
- `survival_min_k` — 253 K from `survival_min_k` (value).

#### Recorded facts

- `heat_capacity_j_k` (quantity) — selected, selected by heat_capacity_j_k. Transcribed from `battery_thermal`. No conditions recorded.
- `mass` (quantity) — unused, matches other_properties. Transcribed from `battery_sheet`. No conditions recorded.
- `nominal_energy` (quantity) — unused, matches other_properties. Derived. Multiply rated charge in A.h by nominal pack voltage in V. No conditions recorded.
- `nominal_voltage` (quantity) — unused, matches other_properties. Transcribed from `battery_sheet`. No conditions recorded.
- `operating_max_k` (quantity) — selected, selected by operating_max_k. Transcribed from `battery_thermal`. No conditions recorded.
- `operating_min_k` (quantity) — selected, selected by operating_min_k. Transcribed from `battery_thermal`. No conditions recorded.
- `rated_charge` (quantity) — unused, matches other_properties. Transcribed from `battery_sheet`. No conditions recorded.
- `survival_max_k` (quantity) — selected, selected by survival_max_k. Transcribed from `battery_thermal`. No conditions recorded.
- `survival_min_k` (quantity) — selected, selected by survival_min_k. Transcribed from `battery_thermal`. No conditions recorded.

#### Other out-of-scope properties

- Only the declared capacity and temperature limits enter the node binding. Matching facts: mass, nominal_energy, nominal_voltage, rated_charge.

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

- `array_conversion_efficiency` (quantity) — selected, selected by array_conversion_efficiency, matches operating_point. Transcribed from `conditioner_sheet`. Recorded conditions: operating_point Nominal input voltages at 25 °C., temperature 25 Cel.
- `charge_regulator_efficiency` (quantity) — selected, selected by charge_regulator_efficiency, matches operating_point. Transcribed from `conditioner_sheet`. Recorded conditions: operating_point Nominal input voltages at 25 °C., temperature 25 Cel.
- `discharge_regulator_efficiency` (quantity) — selected, selected by discharge_regulator_efficiency, matches operating_point. Transcribed from `conditioner_sheet`. Recorded conditions: operating_point Nominal input voltages at 25 °C., temperature 25 Cel.
- `mass` (quantity) — unused, matches mass. Transcribed from `conditioner_sheet`. No conditions recorded.
- `max_array_input_w` (quantity) — selected, selected by max_array_input_w, matches operating_point. Transcribed from `conditioner_sheet`. Recorded conditions: operating_point Nominal input voltages at 25 °C., temperature 25 Cel.

#### Effects outside the model

- This constant converter omits capture and per-channel limits. Electrical arrays specify these on each channel. Neither variant varies efficiency with load. Matching facts: array_conversion_efficiency, charge_regulator_efficiency, discharge_regulator_efficiency, max_array_input_w.

#### Other out-of-scope properties

- Part mass is accounted for in the dry-mass budget. Matching facts: mass.

### point_mass_v1

Binding `example.conditioner_mass`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 1.5 kg from `mass` (value).

#### Recorded facts

- `array_conversion_efficiency` (quantity) — unused, matches non_mass_properties. Transcribed from `conditioner_sheet`. Recorded conditions: operating_point Nominal input voltages at 25 °C., temperature 25 Cel.
- `charge_regulator_efficiency` (quantity) — unused, matches non_mass_properties. Transcribed from `conditioner_sheet`. Recorded conditions: operating_point Nominal input voltages at 25 °C., temperature 25 Cel.
- `discharge_regulator_efficiency` (quantity) — unused, matches non_mass_properties. Transcribed from `conditioner_sheet`. Recorded conditions: operating_point Nominal input voltages at 25 °C., temperature 25 Cel.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `conditioner_sheet`. No conditions recorded.
- `max_array_input_w` (quantity) — unused, matches non_mass_properties. Transcribed from `conditioner_sheet`. Recorded conditions: operating_point Nominal input voltages at 25 °C., temperature 25 Cel.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: array_conversion_efficiency, charge_regulator_efficiency, discharge_regulator_efficiency, max_array_input_w.

## example.drive · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `drive_sheet` matches its cited SHA-256.

### solar_array_drive_v1

Binding `example.drive_binding`, revision 1. Validation evidence: mission_analysis.solar_array_drive.solar_array_drive_v1.

Binding layer `builtin` (public).

#### Binding parameters

- `j1_max_accel_deg_s2` — 0.2 deg/s2 from `j1_max_accel_deg_s2` (value).
- `j1_max_deg` — 170 deg from `j1_max_deg` (value).
- `j1_max_rate_deg_s` — 1 deg/s from `j1_max_rate_deg_s` (value).
- `j1_min_deg` — -170 deg from `j1_min_deg` (value).
- `j2_max_accel_deg_s2` — No fact selected.
- `j2_max_deg` — No fact selected.
- `j2_max_rate_deg_s` — No fact selected.
- `j2_min_deg` — No fact selected.
- `joint_count` — 1 {count} from `joint_count` (value).

#### Recorded facts

- `j1_max_accel_deg_s2` (quantity) — selected, selected by j1_max_accel_deg_s2. Transcribed from `drive_sheet`. No conditions recorded.
- `j1_max_deg` (quantity) — selected, selected by j1_max_deg. Transcribed from `drive_sheet`. No conditions recorded.
- `j1_max_rate_deg_s` (quantity) — selected, selected by j1_max_rate_deg_s. Transcribed from `drive_sheet`. No conditions recorded.
- `j1_min_deg` (quantity) — selected, selected by j1_min_deg. Transcribed from `drive_sheet`. No conditions recorded.
- `joint_count` (quantity) — selected, selected by joint_count. Transcribed from `drive_sheet`. No conditions recorded.
- `mass` (quantity) — unused, matches mass. Transcribed from `drive_sheet`. No conditions recorded.

#### Other out-of-scope properties

- Mass enters the dry mass budget. Matching facts: mass.

### point_mass_v1

Binding `example.drive_mass`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 1 kg from `mass` (value).

#### Recorded facts

- `j1_max_accel_deg_s2` (quantity) — unused, matches non_mass_properties. Transcribed from `drive_sheet`. No conditions recorded.
- `j1_max_deg` (quantity) — unused, matches non_mass_properties. Transcribed from `drive_sheet`. No conditions recorded.
- `j1_max_rate_deg_s` (quantity) — unused, matches non_mass_properties. Transcribed from `drive_sheet`. No conditions recorded.
- `j1_min_deg` (quantity) — unused, matches non_mass_properties. Transcribed from `drive_sheet`. No conditions recorded.
- `joint_count` (quantity) — unused, matches non_mass_properties. Transcribed from `drive_sheet`. No conditions recorded.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `drive_sheet`. No conditions recorded.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: j1_max_accel_deg_s2, j1_max_deg, j1_max_rate_deg_s, j1_min_deg, joint_count.

## example.electric · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `electric_sheet` matches its cited SHA-256.

### point_mass_v1

Binding `example.electric_mass`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 2 kg from `mass` (value).

#### Recorded facts

- `isp_s` (quantity) — unused, matches non_mass_properties. Transcribed from `electric_sheet`. Recorded conditions: input_power 400 W.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `electric_sheet`. No conditions recorded.
- `rated_power_w` (quantity) — unused, matches non_mass_properties. Transcribed from `electric_sheet`. No conditions recorded.
- `thrust_n` (quantity) — unused, matches non_mass_properties. Transcribed from `electric_sheet`. Recorded conditions: input_power 400 W.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: isp_s, rated_power_w, thrust_n.

### fixed_operating_point_v1

Binding `example.electric_value`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `isp_s` — 1200 s from `isp_s` (value).
- `max_duty_fraction` — No fact selected.
- `max_firing_s` — No fact selected.
- `minimum_impulse_ns` — No fact selected.
- `qualified_impulse_ns` — No fact selected.
- `rated_power_w` — 400 W from `rated_power_w` (value).
- `thrust_n` — 0.02 N from `thrust_n` (value).

#### Recorded facts

- `isp_s` (quantity) — selected, selected by isp_s, matches pressure_dependence, power_throttling. Transcribed from `electric_sheet`. Recorded conditions: input_power 400 W.
- `mass` (quantity) — unused, matches dry_mass. Transcribed from `electric_sheet`. No conditions recorded.
- `rated_power_w` (quantity) — selected, selected by rated_power_w, matches power_throttling. Transcribed from `electric_sheet`. No conditions recorded.
- `thrust_n` (quantity) — selected, selected by thrust_n, matches pressure_dependence, power_throttling. Transcribed from `electric_sheet`. Recorded conditions: input_power 400 W.

#### Effects outside the model

- A pin selects one pressure rating. Pressure does not evolve during burns. Matching facts: isp_s, thrust_n.
- The operating point omits throttling curves and power-processing losses. Matching facts: isp_s, rated_power_w, thrust_n.
- Minimum impulse and firing limits do not model pulse-mode Isp losses. No matching fact in this record.
- Catalyst-bed temperature and thermal recovery are unmodelled. No matching fact in this record.
- Installed plume losses require a sourced mode efficiency. No matching fact in this record.
- The resultant force excludes off-axis torque and attitude dynamics. No matching fact in this record.

#### Other out-of-scope properties

- Part mass enters the separately sourced assembly dry mass. Matching facts: mass.

## example.mirror · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `mirror_sheet` matches its cited SHA-256.

### flat_mirror_illumination.v1

Binding `example.mirror_binding`, revision 1. Validation evidence: mission_analysis.model.illumination.flat_mirror_illumination.v1.

Binding layer `builtin` (public).

#### Binding parameters

- `mirror_area_m2` — 400 m2 from `mirror_area_m2` (value).
- `mirror_max_dimension_m` — 20 m from `mirror_max_dimension_m` (value).
- `reflectivity` — 0.9 (dimensionless) from `reflectivity` (value).

#### Recorded facts

- `mass` (quantity) — unused, matches mass. Transcribed from `mirror_sheet`. No conditions recorded.
- `mirror_area_m2` (quantity) — selected, selected by mirror_area_m2. Transcribed from `mirror_sheet`. No conditions recorded.
- `mirror_max_dimension_m` (quantity) — selected, selected by mirror_max_dimension_m. Transcribed from `mirror_sheet`. No conditions recorded.
- `reflectivity` (quantity) — selected, selected by reflectivity. Transcribed from `mirror_sheet`. No conditions recorded.

#### Effects outside the model

- Heat storage and temperature limits belong to a separate thermal resource. No matching fact in this record.
- Ideal flat specular reflection omits surface figure and scatter. No matching fact in this record.
- Reflectivity is independent of wavelength and incidence angle. No matching fact in this record.
- Reflectivity is constant over time. No matching fact in this record.
- The geometric footprint omits aperture diffraction. No matching fact in this record.

#### Other out-of-scope properties

- Part mass does not enter this model. Matching facts: mass.

### point_mass_v1

Binding `example.mirror_mass`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 65 kg from `mass` (value).

#### Recorded facts

- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `mirror_sheet`. No conditions recorded.
- `mirror_area_m2` (quantity) — unused, matches non_mass_properties. Transcribed from `mirror_sheet`. No conditions recorded.
- `mirror_max_dimension_m` (quantity) — unused, matches non_mass_properties. Transcribed from `mirror_sheet`. No conditions recorded.
- `reflectivity` (quantity) — unused, matches non_mass_properties. Transcribed from `mirror_sheet`. No conditions recorded.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: mirror_area_m2, mirror_max_dimension_m, reflectivity.

## example.mirror · revision 2

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `mirror_sheet` matches its cited SHA-256, `mirror_thermal` matches its cited SHA-256.

### flat_mirror_illumination.v1

Binding `example.mirror_binding`, revision 2. Validation evidence: mission_analysis.model.illumination.flat_mirror_illumination.v1.

Binding layer `builtin` (public).

#### Binding parameters

- `mirror_area_m2` — 400 m2 from `mirror_area_m2` (value).
- `mirror_max_dimension_m` — 20 m from `mirror_max_dimension_m` (value).
- `reflectivity` — 0.9 (dimensionless) from `reflectivity` (value).

#### Recorded facts

- `heat_capacity_j_k` (quantity) — unused, matches thermal. Transcribed from `mirror_thermal`. No conditions recorded.
- `mass` (quantity) — unused, matches mass. Transcribed from `mirror_sheet`. No conditions recorded.
- `mirror_area_m2` (quantity) — selected, selected by mirror_area_m2. Transcribed from `mirror_sheet`. No conditions recorded.
- `mirror_max_dimension_m` (quantity) — selected, selected by mirror_max_dimension_m. Transcribed from `mirror_sheet`. No conditions recorded.
- `operating_max_k` (quantity) — unused, matches thermal. Transcribed from `mirror_thermal`. No conditions recorded.
- `operating_min_k` (quantity) — unused, matches thermal. Transcribed from `mirror_thermal`. No conditions recorded.
- `reflectivity` (quantity) — selected, selected by reflectivity. Transcribed from `mirror_sheet`. No conditions recorded.
- `survival_max_k` (quantity) — unused, matches thermal. Transcribed from `mirror_thermal`. No conditions recorded.
- `survival_min_k` (quantity) — unused, matches thermal. Transcribed from `mirror_thermal`. No conditions recorded.

#### Effects outside the model

- Heat storage and temperature limits belong to a separate thermal resource. Matching facts: heat_capacity_j_k, operating_max_k, operating_min_k, survival_max_k, survival_min_k.
- Ideal flat specular reflection omits surface figure and scatter. No matching fact in this record.
- Reflectivity is independent of wavelength and incidence angle. No matching fact in this record.
- Reflectivity is constant over time. No matching fact in this record.
- The geometric footprint omits aperture diffraction. No matching fact in this record.

#### Other out-of-scope properties

- Part mass does not enter this model. Matching facts: mass.

### point_mass_v1

Binding `example.mirror_mass`, revision 2. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 65 kg from `mass` (value).

#### Recorded facts

- `heat_capacity_j_k` (quantity) — unused, matches non_mass_properties. Transcribed from `mirror_thermal`. No conditions recorded.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `mirror_sheet`. No conditions recorded.
- `mirror_area_m2` (quantity) — unused, matches non_mass_properties. Transcribed from `mirror_sheet`. No conditions recorded.
- `mirror_max_dimension_m` (quantity) — unused, matches non_mass_properties. Transcribed from `mirror_sheet`. No conditions recorded.
- `operating_max_k` (quantity) — unused, matches non_mass_properties. Transcribed from `mirror_thermal`. No conditions recorded.
- `operating_min_k` (quantity) — unused, matches non_mass_properties. Transcribed from `mirror_thermal`. No conditions recorded.
- `reflectivity` (quantity) — unused, matches non_mass_properties. Transcribed from `mirror_sheet`. No conditions recorded.
- `survival_max_k` (quantity) — unused, matches non_mass_properties. Transcribed from `mirror_thermal`. No conditions recorded.
- `survival_min_k` (quantity) — unused, matches non_mass_properties. Transcribed from `mirror_thermal`. No conditions recorded.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: heat_capacity_j_k, mirror_area_m2, mirror_max_dimension_m, operating_max_k, operating_min_k, reflectivity, survival_max_k, survival_min_k.

### thermal_network_v1

Binding `example.mirror_thermal`, revision 2. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `heat_capacity_j_k` — 2800 J/K from `heat_capacity_j_k` (value).
- `operating_max_k` — 325 K from `operating_max_k` (value).
- `operating_min_k` — 240 K from `operating_min_k` (value).
- `survival_max_k` — 360 K from `survival_max_k` (value).
- `survival_min_k` — 190 K from `survival_min_k` (value).

#### Recorded facts

- `heat_capacity_j_k` (quantity) — selected, selected by heat_capacity_j_k. Transcribed from `mirror_thermal`. No conditions recorded.
- `mass` (quantity) — unused, matches other_properties. Transcribed from `mirror_sheet`. No conditions recorded.
- `mirror_area_m2` (quantity) — unused, matches other_properties. Transcribed from `mirror_sheet`. No conditions recorded.
- `mirror_max_dimension_m` (quantity) — unused, matches other_properties. Transcribed from `mirror_sheet`. No conditions recorded.
- `operating_max_k` (quantity) — selected, selected by operating_max_k. Transcribed from `mirror_thermal`. No conditions recorded.
- `operating_min_k` (quantity) — selected, selected by operating_min_k. Transcribed from `mirror_thermal`. No conditions recorded.
- `reflectivity` (quantity) — unused, matches other_properties. Transcribed from `mirror_sheet`. No conditions recorded.
- `survival_max_k` (quantity) — selected, selected by survival_max_k. Transcribed from `mirror_thermal`. No conditions recorded.
- `survival_min_k` (quantity) — selected, selected by survival_min_k. Transcribed from `mirror_thermal`. No conditions recorded.

#### Other out-of-scope properties

- Only the declared capacity and temperature limits enter the node binding. Matching facts: mass, mirror_area_m2, mirror_max_dimension_m, reflectivity.

## example.monoprop · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `monoprop_sheet` matches its cited SHA-256.

### point_mass_v1

Binding `example.monoprop_mass`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 0.5 kg from `mass` (value).

#### Recorded facts

- `isp_s` (quantity) — unused, matches non_mass_properties. Transcribed from `monoprop_sheet`. Recorded conditions: inlet_pressure Minimum, typical and maximum at 1, 2 and 3 MPa respectively.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `monoprop_sheet`. No conditions recorded.
- `max_duty_fraction` (quantity) — unused, matches non_mass_properties. Transcribed from `monoprop_sheet`. No conditions recorded.
- `max_firing_s` (quantity) — unused, matches non_mass_properties. Transcribed from `monoprop_sheet`. No conditions recorded.
- `minimum_impulse_ns` (quantity) — unused, matches non_mass_properties. Transcribed from `monoprop_sheet`. No conditions recorded.
- `qualified_impulse_ns` (quantity) — unused, matches non_mass_properties. Transcribed from `monoprop_sheet`. No conditions recorded.
- `thrust_n` (quantity) — unused, matches non_mass_properties. Transcribed from `monoprop_sheet`. Recorded conditions: inlet_pressure Minimum, typical and maximum at 1, 2 and 3 MPa respectively.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: isp_s, max_duty_fraction, max_firing_s, minimum_impulse_ns, qualified_impulse_ns, thrust_n.

### fixed_operating_point_v1

Binding `example.monoprop_max`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `isp_s` — 220 s from `isp_s` (max). Range or tolerance is unused.
- `max_duty_fraction` — 0.8 (dimensionless) from `max_duty_fraction` (value).
- `max_firing_s` — 3000 s from `max_firing_s` (value).
- `minimum_impulse_ns` — 0.01 N.s from `minimum_impulse_ns` (value).
- `qualified_impulse_ns` — 50000 N.s from `qualified_impulse_ns` (value).
- `rated_power_w` — No fact selected.
- `thrust_n` — 1 N from `thrust_n` (max). Range or tolerance is unused.

#### Recorded facts

- `isp_s` (quantity) — selected, selected by isp_s, matches pressure_dependence. Transcribed from `monoprop_sheet`. Recorded conditions: inlet_pressure Minimum, typical and maximum at 1, 2 and 3 MPa respectively.
- `mass` (quantity) — unused, matches dry_mass. Transcribed from `monoprop_sheet`. No conditions recorded.
- `max_duty_fraction` (quantity) — selected, selected by max_duty_fraction, matches pulse_efficiency. Transcribed from `monoprop_sheet`. No conditions recorded.
- `max_firing_s` (quantity) — selected, selected by max_firing_s, matches pulse_efficiency. Transcribed from `monoprop_sheet`. No conditions recorded.
- `minimum_impulse_ns` (quantity) — selected, selected by minimum_impulse_ns, matches pulse_efficiency. Transcribed from `monoprop_sheet`. No conditions recorded.
- `qualified_impulse_ns` (quantity) — selected, selected by qualified_impulse_ns. Transcribed from `monoprop_sheet`. No conditions recorded.
- `thrust_n` (quantity) — selected, selected by thrust_n, matches pressure_dependence. Transcribed from `monoprop_sheet`. Recorded conditions: inlet_pressure Minimum, typical and maximum at 1, 2 and 3 MPa respectively.

#### Effects outside the model

- A pin selects one pressure rating. Pressure does not evolve during burns. Matching facts: isp_s, thrust_n.
- The operating point omits throttling curves and power-processing losses. No matching fact in this record.
- Minimum impulse and firing limits do not model pulse-mode Isp losses. Matching facts: max_duty_fraction, max_firing_s, minimum_impulse_ns.
- Catalyst-bed temperature and thermal recovery are unmodelled. No matching fact in this record.
- Installed plume losses require a sourced mode efficiency. No matching fact in this record.
- The resultant force excludes off-axis torque and attitude dynamics. No matching fact in this record.

#### Other out-of-scope properties

- Part mass enters the separately sourced assembly dry mass. Matching facts: mass.

### fixed_operating_point_v1

Binding `example.monoprop_min`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `isp_s` — 200 s from `isp_s` (min). Range or tolerance is unused.
- `max_duty_fraction` — 0.8 (dimensionless) from `max_duty_fraction` (value).
- `max_firing_s` — 3000 s from `max_firing_s` (value).
- `minimum_impulse_ns` — 0.01 N.s from `minimum_impulse_ns` (value).
- `qualified_impulse_ns` — 50000 N.s from `qualified_impulse_ns` (value).
- `rated_power_w` — No fact selected.
- `thrust_n` — 0.4 N from `thrust_n` (min). Range or tolerance is unused.

#### Recorded facts

- `isp_s` (quantity) — selected, selected by isp_s, matches pressure_dependence. Transcribed from `monoprop_sheet`. Recorded conditions: inlet_pressure Minimum, typical and maximum at 1, 2 and 3 MPa respectively.
- `mass` (quantity) — unused, matches dry_mass. Transcribed from `monoprop_sheet`. No conditions recorded.
- `max_duty_fraction` (quantity) — selected, selected by max_duty_fraction, matches pulse_efficiency. Transcribed from `monoprop_sheet`. No conditions recorded.
- `max_firing_s` (quantity) — selected, selected by max_firing_s, matches pulse_efficiency. Transcribed from `monoprop_sheet`. No conditions recorded.
- `minimum_impulse_ns` (quantity) — selected, selected by minimum_impulse_ns, matches pulse_efficiency. Transcribed from `monoprop_sheet`. No conditions recorded.
- `qualified_impulse_ns` (quantity) — selected, selected by qualified_impulse_ns. Transcribed from `monoprop_sheet`. No conditions recorded.
- `thrust_n` (quantity) — selected, selected by thrust_n, matches pressure_dependence. Transcribed from `monoprop_sheet`. Recorded conditions: inlet_pressure Minimum, typical and maximum at 1, 2 and 3 MPa respectively.

#### Effects outside the model

- A pin selects one pressure rating. Pressure does not evolve during burns. Matching facts: isp_s, thrust_n.
- The operating point omits throttling curves and power-processing losses. No matching fact in this record.
- Minimum impulse and firing limits do not model pulse-mode Isp losses. Matching facts: max_duty_fraction, max_firing_s, minimum_impulse_ns.
- Catalyst-bed temperature and thermal recovery are unmodelled. No matching fact in this record.
- Installed plume losses require a sourced mode efficiency. No matching fact in this record.
- The resultant force excludes off-axis torque and attitude dynamics. No matching fact in this record.

#### Other out-of-scope properties

- Part mass enters the separately sourced assembly dry mass. Matching facts: mass.

### fixed_operating_point_v1

Binding `example.monoprop_typ`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `isp_s` — 210 s from `isp_s` (typ). Range or tolerance is unused.
- `max_duty_fraction` — 0.8 (dimensionless) from `max_duty_fraction` (value).
- `max_firing_s` — 3000 s from `max_firing_s` (value).
- `minimum_impulse_ns` — 0.01 N.s from `minimum_impulse_ns` (value).
- `qualified_impulse_ns` — 50000 N.s from `qualified_impulse_ns` (value).
- `rated_power_w` — No fact selected.
- `thrust_n` — 0.7 N from `thrust_n` (typ). Range or tolerance is unused.

#### Recorded facts

- `isp_s` (quantity) — selected, selected by isp_s, matches pressure_dependence. Transcribed from `monoprop_sheet`. Recorded conditions: inlet_pressure Minimum, typical and maximum at 1, 2 and 3 MPa respectively.
- `mass` (quantity) — unused, matches dry_mass. Transcribed from `monoprop_sheet`. No conditions recorded.
- `max_duty_fraction` (quantity) — selected, selected by max_duty_fraction, matches pulse_efficiency. Transcribed from `monoprop_sheet`. No conditions recorded.
- `max_firing_s` (quantity) — selected, selected by max_firing_s, matches pulse_efficiency. Transcribed from `monoprop_sheet`. No conditions recorded.
- `minimum_impulse_ns` (quantity) — selected, selected by minimum_impulse_ns, matches pulse_efficiency. Transcribed from `monoprop_sheet`. No conditions recorded.
- `qualified_impulse_ns` (quantity) — selected, selected by qualified_impulse_ns. Transcribed from `monoprop_sheet`. No conditions recorded.
- `thrust_n` (quantity) — selected, selected by thrust_n, matches pressure_dependence. Transcribed from `monoprop_sheet`. Recorded conditions: inlet_pressure Minimum, typical and maximum at 1, 2 and 3 MPa respectively.

#### Effects outside the model

- A pin selects one pressure rating. Pressure does not evolve during burns. Matching facts: isp_s, thrust_n.
- The operating point omits throttling curves and power-processing losses. No matching fact in this record.
- Minimum impulse and firing limits do not model pulse-mode Isp losses. Matching facts: max_duty_fraction, max_firing_s, minimum_impulse_ns.
- Catalyst-bed temperature and thermal recovery are unmodelled. No matching fact in this record.
- Installed plume losses require a sourced mode efficiency. No matching fact in this record.
- The resultant force excludes off-axis torque and attitude dynamics. No matching fact in this record.

#### Other out-of-scope properties

- Part mass enters the separately sourced assembly dry mass. Matching facts: mass.

## example.panel · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `panel_sheet` matches its cited SHA-256.

### body_fixed_solar_array_v1

Binding `example.panel_binding`, revision 1. Validation evidence: mission_analysis.resource_generation.solar_array.body_fixed_solar_array_v1.

Binding layer `builtin` (public).

#### Binding parameters

- `area_m2` — 2 m2 from `area_m2` (value).
- `efficiency` — 0.3 (dimensionless) from `efficiency` (value).

#### Recorded facts

- `area_m2` (quantity) — selected, selected by area_m2. Transcribed from `panel_sheet`. No conditions recorded.
- `efficiency` (quantity) — selected, selected by efficiency. Transcribed from `panel_sheet`. No conditions recorded.
- `mass` (quantity) — unused, matches mass. Transcribed from `panel_sheet`. No conditions recorded.

#### Effects outside the model

- Panel efficiency is constant with temperature. No matching fact in this record.
- Panel characteristics do not vary with age. No matching fact in this record.
- The power calculation omits current-voltage curves and maximum power point tracking. No matching fact in this record.

#### Other out-of-scope properties

- Part mass does not enter this model. Matching facts: mass.

### point_mass_v1

Binding `example.panel_mass`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 4 kg from `mass` (value).

#### Recorded facts

- `area_m2` (quantity) — unused, matches non_mass_properties. Transcribed from `panel_sheet`. No conditions recorded.
- `efficiency` (quantity) — unused, matches non_mass_properties. Transcribed from `panel_sheet`. No conditions recorded.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `panel_sheet`. No conditions recorded.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: area_m2, efficiency.

## example.panel · revision 2

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `panel_sheet` matches its cited SHA-256.

### point_mass_v1

Binding `example.panel_mass`, revision 2. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 4 kg from `mass` (value).

#### Recorded facts

- `area_m2` (quantity) — unused, matches non_mass_properties. Transcribed from `panel_sheet`. No conditions recorded.
- `efficiency` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic covered-cell AM0 efficiency at the stated irradiance and temperature. Recorded conditions: basis cell, included none, irradiance 1367 W/m2, spectrum AM0, temperature 28 Cel.
- `gamma_pmp_per_k` (quantity) — unused, matches non_mass_properties. Derived. Sum of the relative Vmp and Imp temperature slopes. No conditions recorded.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `panel_sheet`. No conditions recorded.
- `packing` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic design example at the equipment input. No conditions recorded.
- `relative_imp_slope` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic relative maximum-power-point slope at the reference temperature. No conditions recorded.
- `relative_vmp_slope` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic relative maximum-power-point slope at the reference temperature. No conditions recorded.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: area_m2, efficiency, gamma_pmp_per_k, packing, relative_imp_slope, relative_vmp_slope.

### rated_cell_v2

Binding `example.panel_rating`, revision 1. Validation evidence: mission_analysis.resource_generation.solar_array.rated_cell_v2.

Binding layer `builtin` (public).

#### Binding parameters

- `area_m2` — 2 m2 from `area_m2` (value).
- `efficiency` — 0.3 (dimensionless) from `efficiency` (value).
- `gamma_pmp_per_k` — -0.002 1/K from `gamma_pmp_per_k` (value).
- `mismatch` — No fact selected.
- `packing` — 0.85 (dimensionless) from `packing` (value).
- `wiring` — No fact selected.

#### Recorded facts

- `area_m2` (quantity) — selected, selected by area_m2. Transcribed from `panel_sheet`. No conditions recorded.
- `efficiency` (quantity) — selected, selected by efficiency. Assumed. Synthetic covered-cell AM0 efficiency at the stated irradiance and temperature. Recorded conditions: basis cell, included none, irradiance 1367 W/m2, spectrum AM0, temperature 28 Cel.
- `gamma_pmp_per_k` (quantity) — selected, selected by gamma_pmp_per_k. Derived. Sum of the relative Vmp and Imp temperature slopes. No conditions recorded.
- `mass` (quantity) — unused, matches mass. Transcribed from `panel_sheet`. No conditions recorded.
- `packing` (quantity) — selected, selected by packing. Assumed. Synthetic design example at the equipment input. No conditions recorded.
- `relative_imp_slope` (quantity) — ancestor, input to gamma_pmp_per_k. Assumed. Synthetic relative maximum-power-point slope at the reference temperature. No conditions recorded.
- `relative_vmp_slope` (quantity) — ancestor, input to gamma_pmp_per_k. Assumed. Synthetic relative maximum-power-point slope at the reference temperature. No conditions recorded.

#### Effects outside the model

- The power calculation omits current-voltage curves and maximum power point tracking. No matching fact in this record.
- No cover-glass response, spectral mismatch, thermal transients, angular response beyond cosine or irradiance variability beyond distance scaling. No matching fact in this record.

#### Other out-of-scope properties

- Part mass does not enter this model. Matching facts: mass.

## example.reaction_wheel · revision 2

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `reaction_wheel_sheet` matches its cited SHA-256.

### point_mass_v1

Binding `example.reaction_wheel_mass`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 1.25 kg from `mass` (value).

#### Recorded facts

- `bidirectional` (boolean) — unused, matches non_mass_properties. Assumed. The example assumes symmetric drive capability. The source shows positive speeds only. No conditions recorded.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `max_speed` (quantity) — unused, matches non_mass_properties. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `momentum_capacity` (quantity) — unused, matches non_mass_properties. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `motor_torque` (quantity) — unused, matches non_mass_properties. Derived. Minimum of the digitized samples under assumed piecewise-linear interpolation and symmetric drive over the sampled speed range. No conditions recorded.
- `torque_speed` (curve) — unused, matches non_mass_properties. Digitized from `reaction_wheel_sheet`. No conditions recorded.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: bidirectional, max_speed, momentum_capacity, motor_torque, torque_speed.

### wheel_array_momentum.v2

Binding `example.wheel_binding`, revision 1. Validation evidence: mission_analysis.resource.reaction_wheels.wheel_array_momentum.v2.

Binding layer `builtin` (public).

#### Binding parameters

- `max_motor_torque_nm` — 0.02 N.m from `motor_torque` (value).
- `momentum_capacity_nms` — 0.2 N.m.s from `momentum_capacity` (value).

#### Recorded facts

- `bidirectional` (boolean) — ancestor, input to max_motor_torque_nm. Assumed. The example assumes symmetric drive capability. The source shows positive speeds only. No conditions recorded.
- `mass` (quantity) — unused, matches mass. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `max_speed` (quantity) — unused, matches speed. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `momentum_capacity` (quantity) — selected, selected by momentum_capacity_nms. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `motor_torque` (quantity) — selected, selected by max_motor_torque_nm, matches torque_speed. Derived. Minimum of the digitized samples under assumed piecewise-linear interpolation and symmetric drive over the sampled speed range. No conditions recorded.
- `torque_speed` (curve) — ancestor, input to max_motor_torque_nm, matches torque_speed. Digitized from `reaction_wheel_sheet`. No conditions recorded.

#### Effects outside the model

- Momentum is checked directly, without rotor speed conversion or a separate speed limit. Matching facts: max_speed.
- Bearing friction is omitted. No matching fact in this record.
- Imbalance and wheel-induced jitter are omitted. No matching fact in this record.
- Motor power consumption is omitted. No matching fact in this record.
- The torque limit is constant throughout the speed range. Optional slew timing bounds motor demand using the predicted angular momentum and declared body disturbance. Matching facts: motor_torque, torque_speed.

#### Other out-of-scope properties

- Part mass does not enter this model. Matching facts: mass.

## example.reaction_wheel · revision 3

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `reaction_wheel_sheet` matches its cited SHA-256.

### point_mass_v1

Binding `example.reaction_wheel_mass`, revision 2. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 1.25 kg from `mass` (value).

#### Recorded facts

- `bidirectional` (boolean) — unused, matches non_mass_properties. Assumed. The example assumes symmetric drive capability. The source shows positive speeds only. No conditions recorded.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `max_speed` (quantity) — unused, matches non_mass_properties. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `momentum_capacity` (quantity) — unused, matches non_mass_properties. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `motor_torque` (quantity) — unused, matches non_mass_properties. Derived. Minimum of the digitized samples under assumed piecewise-linear interpolation and symmetric drive over the sampled speed range. No conditions recorded.
- `off_power` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic design example at the equipment input. Recorded conditions: state off.
- `standby_power` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic design example at the equipment input. Recorded conditions: state standby.
- `torque_speed` (curve) — unused, matches non_mass_properties. Digitized from `reaction_wheel_sheet`. No conditions recorded.
- `track_power` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic design example at the equipment input. Recorded conditions: state track.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: bidirectional, max_speed, momentum_capacity, motor_torque, off_power, standby_power, torque_speed, track_power.

### state_power_v1

Binding `example.reaction_wheel_rating`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `off` — 0 W from `off_power` (value).
- `standby` — 1 W from `standby_power` (value).
- `track` — 4 W from `track_power` (value).

#### Recorded facts

- `bidirectional` (boolean) — unused, matches other_properties. Assumed. The example assumes symmetric drive capability. The source shows positive speeds only. No conditions recorded.
- `mass` (quantity) — unused, matches other_properties. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `max_speed` (quantity) — unused, matches other_properties. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `momentum_capacity` (quantity) — unused, matches other_properties. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `motor_torque` (quantity) — unused, matches other_properties. Derived. Minimum of the digitized samples under assumed piecewise-linear interpolation and symmetric drive over the sampled speed range. No conditions recorded.
- `off_power` (quantity) — selected, selected by off. Assumed. Synthetic design example at the equipment input. Recorded conditions: state off.
- `standby_power` (quantity) — selected, selected by standby. Assumed. Synthetic design example at the equipment input. Recorded conditions: state standby.
- `torque_speed` (curve) — unused, matches other_properties. Digitized from `reaction_wheel_sheet`. No conditions recorded.
- `track_power` (quantity) — selected, selected by track. Assumed. Synthetic design example at the equipment input. Recorded conditions: state track.

#### Other out-of-scope properties

- Only equipment input power enters the mode balance. Matching facts: bidirectional, mass, max_speed, momentum_capacity, motor_torque, torque_speed.

### wheel_array_momentum.v2

Binding `example.wheel_binding`, revision 2. Validation evidence: mission_analysis.resource.reaction_wheels.wheel_array_momentum.v2.

Binding layer `builtin` (public).

#### Binding parameters

- `max_motor_torque_nm` — 0.02 N.m from `motor_torque` (value).
- `momentum_capacity_nms` — 0.2 N.m.s from `momentum_capacity` (value).

#### Recorded facts

- `bidirectional` (boolean) — ancestor, input to max_motor_torque_nm. Assumed. The example assumes symmetric drive capability. The source shows positive speeds only. No conditions recorded.
- `mass` (quantity) — unused, matches mass. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `max_speed` (quantity) — unused, matches speed. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `momentum_capacity` (quantity) — selected, selected by momentum_capacity_nms. Transcribed from `reaction_wheel_sheet`. No conditions recorded.
- `motor_torque` (quantity) — selected, selected by max_motor_torque_nm, matches torque_speed. Derived. Minimum of the digitized samples under assumed piecewise-linear interpolation and symmetric drive over the sampled speed range. No conditions recorded.
- `off_power` (quantity) — unused, matches motor_power. Assumed. Synthetic design example at the equipment input. Recorded conditions: state off.
- `standby_power` (quantity) — unused, matches motor_power. Assumed. Synthetic design example at the equipment input. Recorded conditions: state standby.
- `torque_speed` (curve) — ancestor, input to max_motor_torque_nm, matches torque_speed. Digitized from `reaction_wheel_sheet`. No conditions recorded.
- `track_power` (quantity) — unused, matches motor_power. Assumed. Synthetic design example at the equipment input. Recorded conditions: state track.

#### Effects outside the model

- Momentum is checked directly, without rotor speed conversion or a separate speed limit. Matching facts: max_speed.
- Bearing friction is omitted. No matching fact in this record.
- Imbalance and wheel-induced jitter are omitted. No matching fact in this record.
- Motor power consumption is omitted. Matching facts: off_power, standby_power, track_power.
- The torque limit is constant throughout the speed range. Optional slew timing bounds motor demand using the predicted angular momentum and declared body disturbance. Matching facts: motor_torque, torque_speed.

#### Other out-of-scope properties

- Part mass does not enter this model. Matching facts: mass.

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

- `mass` (quantity) — unused, matches mass. Transcribed from `recorder_sheet`. No conditions recorded.
- `max_read_bit_s` (quantity) — selected, selected by max_read_bit_s. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `max_write_bit_s` (quantity) — selected, selected by max_write_bit_s. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `usable_capacity_bit` (quantity) — selected, selected by usable_capacity_bit. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.

#### Effects outside the model

- The recorder tracks aggregate volume. The derived data budget attributes playback by FIFO and rejects incoming overflow. No matching fact in this record.
- Read and write limits are independent. Compression is upstream and usable capacity stays fixed. No matching fact in this record.

#### Other out-of-scope properties

- The battery model accounts for electrical input power. No matching fact in this record.
- Part mass is accounted for in the dry-mass budget. Matching facts: mass.

### point_mass_v1

Binding `example.recorder_mass`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 0.5 kg from `mass` (value).

#### Recorded facts

- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `recorder_sheet`. No conditions recorded.
- `max_read_bit_s` (quantity) — unused, matches non_mass_properties. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `max_write_bit_s` (quantity) — unused, matches non_mass_properties. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `usable_capacity_bit` (quantity) — unused, matches non_mass_properties. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: max_read_bit_s, max_write_bit_s, usable_capacity_bit.

## example.recorder · revision 2

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `recorder_sheet` matches its cited SHA-256.

### fluid_recorder_v1

Binding `example.recorder_binding`, revision 2. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `max_read_bit_s` — 80000000 bit/s from `max_read_bit_s` (value).
- `max_write_bit_s` — 40000000 bit/s from `max_write_bit_s` (value).
- `usable_capacity_bit` — 8000000000 bit from `usable_capacity_bit` (value).

#### Recorded facts

- `mass` (quantity) — unused, matches mass. Transcribed from `recorder_sheet`. No conditions recorded.
- `max_read_bit_s` (quantity) — selected, selected by max_read_bit_s. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `max_write_bit_s` (quantity) — selected, selected by max_write_bit_s. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `off_power` (quantity) — unused, matches equipment_power. Assumed. Synthetic design example at the equipment input. Recorded conditions: state off.
- `standby_power` (quantity) — unused, matches equipment_power. Assumed. Synthetic design example at the equipment input. Recorded conditions: state standby.
- `usable_capacity_bit` (quantity) — selected, selected by usable_capacity_bit. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `write_power` (quantity) — unused, matches equipment_power. Assumed. Synthetic design example at the equipment input. Recorded conditions: state write.

#### Effects outside the model

- The recorder tracks aggregate volume. The derived data budget attributes playback by FIFO and rejects incoming overflow. No matching fact in this record.
- Read and write limits are independent. Compression is upstream and usable capacity stays fixed. No matching fact in this record.

#### Other out-of-scope properties

- The battery model accounts for electrical input power. Matching facts: off_power, standby_power, write_power.
- Part mass is accounted for in the dry-mass budget. Matching facts: mass.

### point_mass_v1

Binding `example.recorder_mass`, revision 2. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 0.5 kg from `mass` (value).

#### Recorded facts

- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `recorder_sheet`. No conditions recorded.
- `max_read_bit_s` (quantity) — unused, matches non_mass_properties. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `max_write_bit_s` (quantity) — unused, matches non_mass_properties. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `off_power` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic design example at the equipment input. Recorded conditions: state off.
- `standby_power` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic design example at the equipment input. Recorded conditions: state standby.
- `usable_capacity_bit` (quantity) — unused, matches non_mass_properties. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `write_power` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic design example at the equipment input. Recorded conditions: state write.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: max_read_bit_s, max_write_bit_s, off_power, standby_power, usable_capacity_bit, write_power.

### state_power_v1

Binding `example.recorder_rating`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `off` — 0 W from `off_power` (value).
- `standby` — 2 W from `standby_power` (value).
- `write` — 5 W from `write_power` (value).

#### Recorded facts

- `mass` (quantity) — unused, matches other_properties. Transcribed from `recorder_sheet`. No conditions recorded.
- `max_read_bit_s` (quantity) — unused, matches other_properties. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `max_write_bit_s` (quantity) — unused, matches other_properties. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `off_power` (quantity) — selected, selected by off. Assumed. Synthetic design example at the equipment input. Recorded conditions: state off.
- `standby_power` (quantity) — selected, selected by standby. Assumed. Synthetic design example at the equipment input. Recorded conditions: state standby.
- `usable_capacity_bit` (quantity) — unused, matches other_properties. Transcribed from `recorder_sheet`. Recorded conditions: operating_point Nominal supply at 25 °C., temperature 25 Cel.
- `write_power` (quantity) — selected, selected by write. Assumed. Synthetic design example at the equipment input. Recorded conditions: state write.

#### Other out-of-scope properties

- Only equipment input power enters the mode balance. Matching facts: mass, max_read_bit_s, max_write_bit_s, usable_capacity_bit.

## example.tank · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `tank_sheet` matches its cited SHA-256.

### point_mass_v1

Binding `example.tank_mass`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 10 kg from `mass` (value).

#### Recorded facts

- `density_kg_m3` (quantity) — unused, matches non_mass_properties. Transcribed from `tank_sheet`. No conditions recorded.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `tank_sheet`. No conditions recorded.
- `max_load_kg` (quantity) — unused, matches non_mass_properties. Transcribed from `tank_sheet`. No conditions recorded.
- `volume_m3` (quantity) — unused, matches non_mass_properties. Transcribed from `tank_sheet`. No conditions recorded.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: density_kg_m3, max_load_kg, volume_m3.

### single_pool_v1

Binding `example.tank_value`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `density_kg_m3` — 1000 kg/m3 from `density_kg_m3` (value).
- `max_load_kg` — 200 kg from `max_load_kg` (value).
- `volume_m3` — 0.25 m3 from `volume_m3` (value).

#### Recorded facts

- `density_kg_m3` (quantity) — selected, selected by density_kg_m3, matches pressurant. Transcribed from `tank_sheet`. No conditions recorded.
- `mass` (quantity) — unused, matches dry_mass. Transcribed from `tank_sheet`. No conditions recorded.
- `max_load_kg` (quantity) — selected, selected by max_load_kg, matches multiple_pools. Transcribed from `tank_sheet`. No conditions recorded.
- `volume_m3` (quantity) — selected, selected by volume_m3, matches pressurant. Transcribed from `tank_sheet`. No conditions recorded.

#### Effects outside the model

- Tank volume and density determine ullage. Pressurant dynamics, dissolution and blowdown are omitted. Matching facts: density_kg_m3, volume_m3.
- The homogeneous load has no mixture-ratio control. No matching fact in this record.
- All modes draw from a single pool. Matching facts: max_load_kg.

#### Other out-of-scope properties

- Part mass enters the separately sourced assembly dry mass. Matching facts: mass.

## example.transceiver · revision 1

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `transceiver_sheet` matches its cited SHA-256.

### point_mass_v1

Binding `example.transceiver_mass`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 1 kg from `mass` (value).

#### Recorded facts

- `frequency` (quantity) — unused, matches non_mass_properties. Transcribed from `transceiver_sheet`. No conditions recorded.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `transceiver_sheet`. No conditions recorded.
- `modulation` (text) — unused, matches non_mass_properties. Transcribed from `transceiver_sheet`. No conditions recorded.
- `output_ambient` (quantity) — unused, matches non_mass_properties. Transcribed from `transceiver_sheet`. Recorded conditions: temperature 25 Cel.
- `output_hot` (quantity) — unused, matches non_mass_properties. Transcribed from `transceiver_sheet`. Recorded conditions: temperature 60 Cel.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: frequency, modulation, output_ambient, output_hot.

## example.transceiver · revision 2

Record layer `builtin` (public). Curation is unreviewed. Document bytes: `transceiver_sheet` matches its cited SHA-256.

### point_mass_v1

Binding `example.transceiver_mass`, revision 2. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `unit_mass_kg` — 1 kg from `mass` (value).

#### Recorded facts

- `frequency` (quantity) — unused, matches non_mass_properties. Transcribed from `transceiver_sheet`. No conditions recorded.
- `mass` (quantity) — selected, selected by unit_mass_kg. Transcribed from `transceiver_sheet`. No conditions recorded.
- `modulation` (text) — unused, matches non_mass_properties. Transcribed from `transceiver_sheet`. No conditions recorded.
- `off_power` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic design example at the equipment input. Recorded conditions: state off.
- `output_ambient` (quantity) — unused, matches non_mass_properties. Transcribed from `transceiver_sheet`. Recorded conditions: temperature 25 Cel.
- `output_hot` (quantity) — unused, matches non_mass_properties. Transcribed from `transceiver_sheet`. Recorded conditions: temperature 60 Cel.
- `receive_power` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic design example at the equipment input. Recorded conditions: state receive.
- `transmit_power` (quantity) — unused, matches non_mass_properties. Assumed. Synthetic design example at the equipment input. Recorded conditions: state transmit.

#### Effects outside the model

- No centre of mass, inertia, or dispersion beyond the selected mass statistic. No matching fact in this record.

#### Other out-of-scope properties

- Only the selected dry mass contributes to the roll-up. Matching facts: frequency, modulation, off_power, output_ambient, output_hot, receive_power, transmit_power.

### state_power_v1

Binding `example.transceiver_rating`, revision 1. Validation evidence: no linked validation record.

Binding layer `builtin` (public).

#### Binding parameters

- `off` — 0 W from `off_power` (value).
- `receive` — 8 W from `receive_power` (value).
- `transmit` — 28 W from `transmit_power` (value).

#### Recorded facts

- `frequency` (quantity) — unused, matches other_properties. Transcribed from `transceiver_sheet`. No conditions recorded.
- `mass` (quantity) — unused, matches other_properties. Transcribed from `transceiver_sheet`. No conditions recorded.
- `modulation` (text) — unused, matches other_properties. Transcribed from `transceiver_sheet`. No conditions recorded.
- `off_power` (quantity) — selected, selected by off. Assumed. Synthetic design example at the equipment input. Recorded conditions: state off.
- `output_ambient` (quantity) — unused, matches other_properties. Transcribed from `transceiver_sheet`. Recorded conditions: temperature 25 Cel.
- `output_hot` (quantity) — unused, matches other_properties. Transcribed from `transceiver_sheet`. Recorded conditions: temperature 60 Cel.
- `receive_power` (quantity) — selected, selected by receive. Assumed. Synthetic design example at the equipment input. Recorded conditions: state receive.
- `transmit_power` (quantity) — selected, selected by transmit. Assumed. Synthetic design example at the equipment input. Recorded conditions: state transmit.

#### Other out-of-scope properties

- Only equipment input power enters the mode balance. Matching facts: frequency, mass, modulation, output_ambient, output_hot.
