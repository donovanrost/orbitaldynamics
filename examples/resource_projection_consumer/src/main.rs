use orbital_resources_projection::{Initial, Projection, Step};

fn main() {
    for line in include_str!("../projection.txt")
        .lines()
        .filter(|s| !s.starts_with('#'))
    {
        let mut fields = line.split_whitespace();
        let status = fields.next().unwrap();
        let [offered, fill, overflow, energy]: [f64; 4] = fields
            .map(|s| s.parse().unwrap())
            .collect::<Vec<_>>()
            .try_into()
            .unwrap();
        let mut plan = Projection::new(Initial {
            storage_used_mb: Some(95.),
            storage_capacity_mb: Some(100.),
            battery_used_wh: Some(9.),
            battery_capacity_wh: Some(10.),
            downlink_capacity_mb: None,
        })
        .unwrap();
        // Eligibility is a caller decision. Even a projected contact is hypothetical.
        if status != "none" {
            let service = if status == "tentative" {
                Step::default()
            } else {
                Step {
                    offered_mb: offered,
                    battery_delta_wh: 2.,
                    ..Step::default()
                }
            };
            plan.advance(service).unwrap();
        }
        let row = plan
            .advance(Step {
                produced_mb: 10.,
                battery_delta_wh: 3.,
                ..Step::default()
            })
            .unwrap();
        assert_eq!(row.storage_used_mb, Some(fill));
        assert_eq!(plan.overflow_mb(), Some(overflow));
        assert_eq!(row.battery_used_wh, Some(energy));
        assert_eq!(row.overuse_wh, Some(energy - 10.));
    }
}
