use std::collections::BTreeMap;
pub const CASES: [(&str, &str); 5] = [
    ("nominal", ""),
    ("battery", include_str!("../scenarios/battery")),
    ("recorder", include_str!("../scenarios/recorder")),
    ("keepout", include_str!("../scenarios/keepout")),
    ("contact", include_str!("../scenarios/contact")),
];
pub type Input = BTreeMap<&'static str, Vec<f64>>;
pub fn input(delta: &'static str) -> Input {
    let mut rows = Input::new();
    for table in [include_str!("../scenarios/nominal"), delta] {
        let mut seen = std::collections::BTreeSet::new();
        for line in table.lines() {
            let mut fields = line.split_whitespace();
            let key = fields.next().unwrap();
            assert!(seen.insert(key));
            let n = match key {
                "position_km" | "velocity_km_s" | "target_deg" | "station_deg"
                | "reference_look" | "dwell_s" | "inertia_kg_m2" | "bright" | "cone_axis"
                | "roll" | "tx_pattern" | "rx_pattern" => 3,
                "rate_deg_s"
                | "accel_deg_s2"
                | "settle_s"
                | "cone_deg"
                | "half_fov_deg"
                | "sensor_bps"
                | "frequency_hz"
                | "power_w"
                | "clock_sps"
                | "acquisition_s"
                | "grant_s"
                | "capacity_bit"
                | "backlog_bit"
                | "battery_wh"
                | "initial_wh"
                | "floor_soc"
                | "mu_km3_s2"
                | "j2"
                | "radius_km"
                | "inverse_flattening"
                | "spin_rad_s"
                | "horizon_s"
                | "anchor_s"
                | "rk4_s"
                | "scan_s"
                | "root_s"
                | "guard_s"
                | "wheel_nms"
                | "motor_nm"
                | "momentum_headroom"
                | "torque_headroom"
                | "line_loss_db"
                | "temperature_k"
                | "es_n0_db"
                | "margin_db"
                | "bandwidth_hz"
                | "roll_off"
                | "bits_per_symbol"
                | "link_step_s"
                | "link_tolerance_s"
                | "polarization"
                | "implementation_loss_db"
                | "modulation_loss_db" => 1,
                "net_w" | "mount_wxyz" => 4,
                _ => panic!("unknown field {key}"),
            };
            let values: Vec<f64> = fields.map(|v| v.parse().unwrap()).collect();
            assert!(
                values.len() == n && values.iter().all(|v| v.is_finite()),
                "{key}"
            );
            rows.insert(key, values);
        }
    }
    assert_eq!(rows.len(), 57);
    assert_eq!(
        (
            rows["position_km"][2],
            rows["velocity_km_s"][2],
            rows["station_deg"][0],
            rows["target_deg"][0]
        ),
        (0., 0., 0., 0.)
    );
    rows
}
pub fn vector(v: &[f64]) -> orbital_attitude_slew::V {
    orbital_attitude_slew::V(v.try_into().unwrap())
}
