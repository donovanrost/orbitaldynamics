use orbital_maneuver_design_budget::*;

fn mode(thrust: f64) -> Mode {
    Mode {
        point: OperatingPoint::checked(
            thrust,
            100.,
            thrust / (100. * G0_M_S2),
            Vector3([1., 0., 0.]),
            f64::sqrt,
        )
        .unwrap(),
        units: vec![Unit {
            index: 0,
            thrust_n: thrust,
            minimum_impulse_ns: Some(1.),
            max_firing_s: Some(2.),
            qualified_impulse_ns: Some(3.),
            max_duty_fraction: Some(0.5),
        }],
    }
}
fn allocation(entry: usize, measure: Measure, margin: Margin) -> Demand {
    Demand {
        entry,
        mode: 0,
        window_s: None,
        cost: Cost::Allocation { measure, margin },
    }
}
fn mass(entry: usize, kg: f64) -> Demand {
    allocation(entry, Measure::Propellant(kg), Margin::None)
}

#[test]
fn strict_series_switch_and_small_deltas() {
    let edge = 1e-4_f64;
    for x in [1e-20, edge.next_down(), edge, edge.next_up(), 1.] {
        let kg = propellant_kg(1., x, 1.).unwrap();
        let dv = capacity_m_s(x, 1., 1.).unwrap();
        assert!((kg + (-x).exp_m1()).abs() <= 2e-12 * x);
        assert!((dv - x.ln_1p()).abs() <= 2e-12 * x);
        if x < edge {
            assert_eq!(kg, x * (1. - x * (0.5 - x * (1. / 6. - x / 24.))));
            assert_eq!(dv, x * (1. - x * (0.5 - x * (1. / 3. - x / 4.))));
        } else {
            assert_eq!(kg, 1. - (-x).exp());
            assert_eq!(dv, (1. + x).ln());
        }
    }
}

#[test]
fn charge_boundary_and_unreachable_errors() {
    let b = Balance::checked(4., 1.).unwrap();
    let bad = Pending {
        entry: 1,
        key: None,
        stale_mass_kg: None,
    };
    for steps in [0, 90, 91] {
        let amount = f64::from_bits(1f64.to_bits() + steps);
        let d = mass(0, amount);
        let r = replay(b, &[mode(1.)], &[d], None).unwrap();
        if steps == 91 {
            assert_eq!(r.balance, b);
            assert_eq!(r.impulses_ns, [None]);
            assert!(r.rows[0].checks.is_empty());
            assert!(
                matches!(r.rows[0].failure,Some(Failure::Exhausted{shortfall_kg,..}) if shortfall_kg==amount-1.)
            );
            assert_eq!(
                replay(b, &[mode(1.)], &[d, mass(1, f64::NAN)], Some(bad))
                    .unwrap()
                    .rows
                    .len(),
                1
            );
        } else {
            assert_eq!(r.balance.usable_kg(), 0.);
            assert_eq!(r.balance.consumed_kg(), 1.);
            assert_eq!(
                replay(b, &[mode(1.)], &[d], Some(bad)).unwrap_err(),
                Error::Pending(1)
            );
        }
    }
}

#[test]
fn duplicate_precedes_stale_and_stale_precedes_pending() {
    let b = Balance::checked(4., 1.).unwrap();
    let d = Demand {
        entry: 0,
        mode: 0,
        window_s: None,
        cost: Cost::Impulse {
            key: 3,
            before_kg: 6.,
            delta_v_m_s: 100.,
        },
    };
    let p = Pending {
        entry: 1,
        key: Some(3),
        stale_mass_kg: Some(5.),
    };
    assert_eq!(
        replay(b, &[mode(1.)], &[d], Some(p)).unwrap_err(),
        Error::Duplicate(1)
    );
    assert_eq!(
        replay(b, &[mode(1.)], &[d], Some(Pending { key: Some(4), ..p })).unwrap_err(),
        Error::Stale(1)
    );
    assert_eq!(
        replay(b, &[mode(1.)], &[d, d], None).unwrap_err(),
        Error::Duplicate(0)
    );
}

#[test]
fn cumulative_ratings_and_window_reset() {
    let b = Balance::checked(4., 1.).unwrap();
    let modes = [mode(1.), mode(2.)];
    let flow = modes[0].point.mass_flow_kg_s();
    let burn = |entry, mode, key, before_kg| Demand {
        entry,
        mode,
        window_s: Some(2.),
        cost: Cost::Finite {
            key,
            before_kg,
            delta_v_m_s: 0.2,
            duration_s: 1.,
        },
    };
    let r = replay(
        b,
        &modes,
        &[
            burn(0, 0, 1, 5.),
            burn(0, 0, 2, 5. - flow),
            burn(2, 1, 3, 5. - 2. * flow),
        ],
        None,
    )
    .unwrap();
    assert_eq!(r.rows[0].failure, None);
    assert_eq!(r.rows[1].checks[0].duty_cycle, Some(false));
    assert_eq!(r.rows[2].checks[0].duty_cycle, Some(true));
    assert_eq!(r.rows[2].checks[0].qualified_impulse, Some(false));
    assert_eq!(r.rows[2].failure, Some(Failure::Limit));
    assert_eq!(r.impulses_ns, [Some(4.)]);
    assert_eq!(r.balance.consumed_kg(), 4. * flow);
}

#[test]
fn margins_ranges_and_shortfall() {
    let b = Balance::checked(4., 1.).unwrap();
    let run = |measure, margin| replay(b, &[mode(1.)], &[allocation(3, measure, margin)], None);
    let r = run(
        Measure::Repeated {
            count: 2.,
            each_m_s: 50.,
        },
        Margin::CountFactor(2.),
    )
    .unwrap();
    assert_eq!(r.rows[0].total_delta_v_m_s, 200.);
    let r = run(
        Measure::Rate {
            m_s_per_year: 100.,
            years: 2.,
        },
        Margin::PropellantFraction(1.),
    )
    .unwrap();
    let Some(Failure::Exhausted { shortfall_m_s, .. }) = r.rows[0].failure else {
        panic!()
    };
    assert!((shortfall_m_s - (200. - 980.665 * (5_f64 / 4.5).ln())).abs() < 1e-12);
    for (m, f) in [
        (Measure::DeltaV(f64::MAX), Margin::DeltaVFraction(2.)),
        (
            Measure::Propellant(f64::MAX),
            Margin::PropellantFraction(2.),
        ),
        (
            Measure::Repeated {
                count: 2.,
                each_m_s: f64::MAX,
            },
            Margin::None,
        ),
        (Measure::DeltaV(-1.), Margin::None),
        (Measure::Propellant(1.), Margin::CountFactor(2.)),
    ] {
        assert_eq!(run(m, f).unwrap_err(), Error::InvalidQuantity(3));
    }
}
