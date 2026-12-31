//! Budget a simulated transfer. No command or firing authority is implied.
use orbital_maneuver_design_budget::{
    Balance, Cost, Demand, Failure, Margin, Measure, Mode, OperatingPoint, Unit, Vector3, replay,
};

fn main() {
    // The four synthetic 1 N units are canted ten degrees. Preserve the
    // compiled point and use independent geometry for the reference below.
    let point = OperatingPoint::checked(
        3.939231012048832,
        216.65770566268574,
        0.001854029478141688,
        Vector3([1., 0., 0.]),
        f64::sqrt,
    )
    .unwrap();
    let units = (0..4)
        .map(|index| Unit {
            index,
            thrust_n: 1.,
            minimum_impulse_ns: Some(0.01),
            max_firing_s: Some(3000.),
            qualified_impulse_ns: Some(50000.),
            max_duty_fraction: Some(0.8),
        })
        .collect();
    let modes = [Mode { point, units }];
    let held = 1.;
    let initial = Balance::checked(29. + held, 71. - held).unwrap();
    // Magnitude from the catalog-bound constrained ground solve, in km/s.
    let dv = 2.4570386357011866 * 1000.;
    let injection = Demand {
        entry: 0,
        mode: 0,
        window_s: None,
        cost: Cost::Impulse {
            key: 0,
            before_kg: 100.,
            delta_v_m_s: dv,
        },
    };
    let prior = Demand {
        cost: Cost::Allocation {
            measure: Measure::Propellant(10.),
            margin: Margin::None,
        },
        ..injection
    };
    let radius = 6569.4774;
    let apogee = 6378.1363 + 35781.34857;
    let ideal = (398600.4415_f64 / radius).sqrt()
        * ((2_f64 * apogee / (radius + apogee)).sqrt() - 1.)
        * 1000.;
    assert!((dv - ideal).abs() < 1e-5);
    let fraction = -(-ideal / (220. * 10_f64.to_radians().cos() * 9.80665)).exp_m1();
    for demands in [
        vec![injection],
        vec![
            prior,
            Demand {
                entry: 1,
                ..injection
            },
        ],
    ] {
        let report = replay(initial, &modes, &demands, None).unwrap();
        println!("initial usable {} kg, held {held} kg", initial.usable_kg());
        for row in &report.rows {
            println!(
                "entry {} delta-v {} m/s, required {} kg, charged {} kg, equivalent duration {} s, consumed {} kg, usable {} kg, outcome {:?}",
                row.entry,
                row.total_delta_v_m_s,
                row.required_kg,
                row.charged_kg,
                row.duration_s,
                row.after.consumed_kg(),
                row.after.usable_kg(),
                row.failure
            );
        }
        let last = report.rows.last().unwrap();
        assert!((last.required_kg - last.mass_before_kg * fraction).abs() < 1e-6);
        assert!((last.duration_s - last.required_kg * 220. * 9.80665 / 4.).abs() < 1e-9);
        if demands.len() == 1 {
            assert_eq!(last.failure, None);
            assert!((report.balance.usable_kg() - (70. - 100. * fraction)).abs() < 1e-6);
            assert_eq!(last.checks[0].continuous_firing, None);
        } else {
            let Some(Failure::Exhausted { shortfall_kg, .. }) = last.failure else {
                panic!("expected refusal")
            };
            assert!((shortfall_kg - (90. * fraction - 60.)).abs() < 1e-6);
            assert_eq!(last.charged_kg, 0.);
            assert!(last.checks.is_empty());
            assert_eq!(report.balance, report.rows[0].after);
            assert_eq!(report.balance.usable_kg(), 60.);
            assert_eq!(report.impulses_ns, [Some(report.rows[0].duration_s); 4]);
        }
        println!(
            "final usable {} kg, held {held} kg",
            report.balance.usable_kg()
        );
    }
}
