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
                | "reference_look" | "dwell_s" => 3,
                "net_w" => 4,
                "rate_deg_s" | "accel_deg_s2" | "settle_s" | "cone_deg" | "half_fov_deg"
                | "sensor_bps" | "frequency_hz" | "power_w" | "clock_sps" | "acquisition_s"
                | "grant_s" | "capacity_bit" | "backlog_bit" | "battery_wh" | "initial_wh"
                | "floor_soc" => 1,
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
    rows
}
