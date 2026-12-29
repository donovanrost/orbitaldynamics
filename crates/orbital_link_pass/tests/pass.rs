use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
use orbital_link_pass::*;
use std::f64::consts::PI;
const CONTACT: Contact = Contact {
    starts_at_s: 0.,
    ends_at_s: 600.,
};
const CONTROLS: Controls = Controls {
    max_step_s: 10.,
    time_tolerance_s: 0.001,
};
const POLICY: Policy = Policy {
    minimum_elevation_deg: 5.,
    acquisition_s: 2.,
};
const MODE: Transmission = Transmission {
    threshold: Threshold::EsN0(2.),
    implementation_loss_db: 0.,
    modulation_loss_db: 0.,
    required_margin_db: 1.,
    net_bits_per_symbol: 1.,
    roll_off: 0.25,
    allocated_bandwidth_hz: 5e6,
};
fn clocks() -> Vec<Clock> {
    MODE.prepare(&[4e6, 2e5, 1e6]).unwrap()
}
fn radio() -> Radio {
    let end = Terminal {
        pattern: Pattern::Isotropic { gain_dbi: 0. },
        polarization: 1.,
    };
    Radio {
        spacecraft: end,
        ground: end,
        frequency_hz: 2.2e9,
        transmit_power_w: 10.,
        line_loss_db: 1.,
        system_temperature_k: 250.,
    }
}
fn geometry(range_km: f64, elevation_deg: f64) -> Geometry {
    let axes = Triad::from_rotation(UnitQuaternion::checked(Quaternion([1., 0., 0., 0.])).unwrap());
    Geometry {
        range_km,
        elevation_deg,
        pointing: Some(Pointing {
            los: Vector3([0., 0., 1.]),
            spacecraft: axes,
            ground: axes,
            relative_tilt_deg: None,
        }),
    }
}
fn pass(g: impl Fn(f64) -> Geometry) -> PassService {
    solve(&radio(), CONTACT, CONTROLS, POLICY, &clocks(), |t| {
        Ok::<_, ()>(g(t))
    })
    .unwrap()
}

#[test]
fn frontier_and_radio_reference() {
    let rows = clocks();
    assert_eq!(
        rows.iter()
            .map(|c| (
                c.closure_c_n0_db_hz,
                c.symbol_rate_sps,
                c.information_rate_bps,
                c.occupied_bandwidth_hz
            ))
            .collect::<Vec<_>>(),
        [
            (56.01029995663981, 2e5, 2e5, 2.5e5),
            (63., 1e6, 1e6, 1.25e6),
            (69.02059991327963, 4e6, 4e6, 5e6)
        ]
    );
    assert_eq!(
        Transmission {
            threshold: Threshold::EbN0 {
                db: 2.,
                reference_bits_per_symbol: 1.
            },
            ..MODE
        }
        .prepare(&[2e5, 1e6, 4e6, f64::MAX])
        .unwrap(),
        rows
    );
    assert_eq!(
        MODE.prepare(&[1., 1.]),
        Err(TransmissionError::DuplicateSymbolRate)
    );
    assert_eq!(
        MODE.prepare(&[4e6 + 1.]),
        Err(TransmissionError::NoRateFitsAllocation)
    );
    // Same declarations and binary64 values as ground Radio.sample.
    let mut r = radio();
    assert_eq!(
        r.sample(geometry(100., 5.), 5.),
        Ok(Reception::Cn0DbHz(74.32353024816979))
    );
    r.spacecraft.polarization = 0.6;
    r.ground.polarization = 0.4;
    for (pattern, expected) in [
        (
            Pattern::Isotropic { gain_dbi: 0. },
            [60.23259488872276, 60.10081682446895],
        ),
        (
            Pattern::Gaussian {
                peak_dbi: 6.,
                width_deg: 80.,
                floor_dbi: -25.,
            },
            [63.6837398529446, 63.55196178869079],
        ),
        (
            Pattern::Cosine {
                peak_dbi: 6.,
                exponent: 3.,
                floor_dbi: -25.,
            },
            [63.32529449848107, 63.19351643422726],
        ),
    ] {
        r.spacecraft.pattern = pattern;
        for (tilt, v) in [None, Some(17.)].into_iter().zip(expected) {
            let mut g = geometry(500., 45.);
            let p = g.pointing.as_mut().unwrap();
            p.los = Vector3([0.6, 0., 0.8]);
            p.relative_tilt_deg = tilt;
            assert_eq!(r.sample(g, 5.), Ok(Reception::Cn0DbHz(v)));
        }
    }
    let mut g = geometry(500., 45.);
    g.pointing.as_mut().unwrap().los = Vector3([1., 0., 0.]);
    assert_eq!(r.sample(g, 5.), Err(RadioError::UndefinedMajorAxis));
    g.pointing = None;
    assert_eq!(r.sample(g, 46.), Ok(Reception::Masked));
    assert_eq!(r.sample(g, 45.), Err(RadioError::MissingPointing));
    r.spacecraft.polarization = -1.;
    r.ground.polarization = 1.;
    assert_eq!(
        r.sample(geometry(500., 45.), 5.),
        Ok(Reception::PolarizationNull)
    );
}

#[test]
fn constant_and_interrupted() {
    let p = pass(|_| geometry(100., 5.));
    assert_eq!(p.supported_bits, 598. * 4e6);
    assert_eq!(p.evaluation_count, 61);
    assert_eq!(p.elevation_dwell_s[1], 600.);
    let m = p.margin.unwrap();
    assert_eq!((m.minimum_at_s, m.maximum_at_s), (0., 600.));
    assert_eq!(p.intervals().collect::<Vec<_>>(), [(2., 600., 4e6)]);
    let p = pass(|t| geometry(100., if (81. ..99.).contains(&t) { 0. } else { 30. }));
    assert_eq!(p.evaluation_count, 89);
    assert_eq!(p.segments.len(), 2);
    assert_eq!(p.supported_bits, 2_311_998_046.875);
    assert!((p.supported_bits - (600. - 18. - 4.) * 4e6).abs() < 2. * 0.001 * 4e6);
    for (range, el, acq) in [
        (100., 4., 0.),
        (1e7, 30., 0.),
        (100., 30., 600.),
        (100., 30., 601.),
    ] {
        let p = solve(
            &radio(),
            CONTACT,
            CONTROLS,
            Policy {
                acquisition_s: acq,
                ..POLICY
            },
            &clocks(),
            |_| Ok::<_, ()>(geometry(range, el)),
        )
        .unwrap();
        assert_eq!(
            (p.clock_index, p.status, p.supported_bits),
            (0, Status::NoUsableInterval, 0.)
        );
        assert_eq!(p.margin.is_none(), el < 5.);
    }
}

#[test]
fn independent_overhead_range_crossing() {
    let (r, e) = (6878_f64, 6378_f64);
    let omega = (398600.4418 / r.powi(3)).sqrt();
    let p = pass(|t| {
        geometry(
            (r * r + e * e - 2. * r * e * (omega * (t - 300.)).cos()).sqrt(),
            45.,
        )
    });
    // Invert the linear free-space power equation, then the law of cosines.
    let mut best = (0., 0., 0.);
    for rate in [2e5, 1e6, 4e6] {
        let range = 299792458. / (4. * PI * 2.2e9)
            * (10. / (1.380649e-23 * 250. * rate * 10_f64.powf(0.4))).sqrt()
            / 1000.;
        let half = (((r * r + e * e - range * range) / (2. * r * e))
            .clamp(-1., 1.)
            .acos()
            / omega)
            .min(300.);
        let bits = (2. * half - 2.).max(0.) * rate;
        if bits > best.0 {
            best = (bits, rate, half)
        }
    }
    assert_eq!(p.symbol_rate_sps, best.1);
    assert!((0. ..=2. * 0.001 * best.1).contains(&(best.0 - p.supported_bits)));
    assert!((0. ..=0.001).contains(&(p.segments[0].closure_start_s - (300. - best.2))));
    assert!((0. ..=0.001).contains(&(300. + best.2 - p.segments[0].ends_at_s)));
    assert_eq!(
        (p.evaluation_count, p.supported_bits),
        (89, 35317529.296875)
    );
}

#[test]
fn equality_tie_order_and_sampling_limit() {
    let rows = MODE.prepare(&[2., 1.]).unwrap();
    let mut times = vec![];
    let policy = Policy {
        acquisition_s: 0.,
        ..POLICY
    };
    let c = Contact {
        ends_at_s: 4.,
        ..CONTACT
    };
    let k = Controls {
        max_step_s: 1.,
        time_tolerance_s: 0.125,
    };
    let p = solve_sampled(c, k, policy, &rows, |t| {
        times.push(t);
        Ok::<_, ()>((5., Some(rows[usize::from(t <= 2.)].closure_c_n0_db_hz)))
    })
    .unwrap();
    assert_eq!(times, [0., 1., 2., 3., 4., 2.5, 2.25, 2.125]);
    assert_eq!((p.clock_index, p.supported_bits), (0, 4.));
    let mask = solve_sampled(c, k, policy, &rows, |t| {
        Ok::<_, ()>((t + 4.5, (t >= 0.5).then_some(rows[0].closure_c_n0_db_hz)))
    })
    .unwrap();
    assert_eq!(mask.segments[0].closure_start_s, 0.5);
    let outage = |step| {
        solve_sampled(
            c,
            Controls {
                max_step_s: step,
                ..k
            },
            policy,
            &rows,
            |t| Ok::<_, ()>((5., (!(0.25..0.75).contains(&t)).then_some(100.))),
        )
        .unwrap()
    };
    assert_eq!(outage(1.).segments.len(), 1);
    assert_eq!(outage(0.25).segments.len(), 2);
}

#[test]
fn reject_incomplete_or_misordered_probes() {
    let obs = |t| Observation {
        time_s: t,
        elevation_deg: 5.,
        cn0_db_hz: Some(if t < 1. { 100. } else { 0. }),
    };
    let Step::Probe(s) = Search::start(
        Contact {
            ends_at_s: 1.,
            ..CONTACT
        },
        Controls {
            max_step_s: 1.,
            time_tolerance_s: 0.5,
        },
        POLICY,
        &clocks(),
        vec![obs(0.), obs(1.)],
    )
    .unwrap() else {
        panic!()
    };
    for probes in [vec![], vec![obs(0.25)], vec![obs(0.5), obs(0.5)]] {
        assert!(matches!(s.supply(&probes), Err(Error::ProbeSequence)));
    }
    let Step::Done(p) = s.supply(&[obs(0.5)]).unwrap() else {
        panic!()
    };
    assert_eq!(p.evaluation_count, 3);
}

#[test]
fn seeded_run_lengths() {
    let mut seed = 171923_u64;
    let rows = clocks();
    for _ in 0..30 {
        let levels: Vec<_> = (0..24)
            .map(|_| {
                seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
                (seed >> 62) as usize
            })
            .collect();
        let p = solve_sampled(
            Contact {
                ends_at_s: 24.,
                ..CONTACT
            },
            Controls {
                max_step_s: 1.,
                time_tolerance_s: 1e-7,
            },
            Policy {
                acquisition_s: 0.25,
                ..POLICY
            },
            &rows,
            |t| {
                let level = levels[(t as usize).min(23)];
                Ok::<_, ()>((
                    45.,
                    Some(if level == 0 {
                        0.
                    } else {
                        rows[level - 1].closure_c_n0_db_hz
                    }),
                ))
            },
        )
        .unwrap();
        let mut expected = 0_f64;
        for (i, row) in rows.iter().enumerate() {
            let mut duration = 0.;
            let mut prev = false;
            for &level in &levels {
                if level > i {
                    duration += if prev { 1. } else { 0.75 }
                }
                prev = level > i;
            }
            expected = expected.max(duration * row.information_rate_bps);
        }
        assert!((p.supported_bits - expected).abs() <= 24. * 4e6 * 1e-7);
    }
}

#[test]
fn inclusive_midpoint_and_provider_failure_order() {
    let row = clocks()[0];
    let c = Contact {
        ends_at_s: 2.,
        ..CONTACT
    };
    let k = Controls {
        max_step_s: 2.,
        time_tolerance_s: 0.125,
    };
    let policy = Policy {
        acquisition_s: 0.,
        ..POLICY
    };
    let mut requested = Vec::new();
    let result = solve_sampled(c, k, policy, &[row], |t| {
        requested.push(t);
        if t == 0.75 {
            return Err("failed probe");
        }
        Ok((5., Some(row.closure_c_n0_db_hz + (t - 1.))))
    });
    assert_eq!(result, Err(SolveError::Provider("failed probe")));
    assert_eq!(requested, [0., 2., 1., 0.5, 0.75]);
    let pass = solve_sampled(c, k, policy, &[row], |t| {
        Ok::<_, ()>((5., Some(row.closure_c_n0_db_hz + (t - 1.))))
    })
    .unwrap();
    assert_eq!(pass.segments[0].closure_start_s, 1.);
    assert_eq!(pass.supported_bits, row.information_rate_bps);
}

#[test]
fn null_and_precision_boundaries() {
    let mut r = radio();
    r.ground.polarization = -1.;
    let a = solve(&r, CONTACT, CONTROLS, POLICY, &clocks(), |_| {
        Ok::<_, ()>(geometry(100., 90.))
    })
    .unwrap();
    assert_eq!(a.margin, None);
    assert_eq!(a.elevation_dwell_s[17], 600.);
    assert_eq!(a.status, Status::NoUsableInterval);
    let t = 1e12_f64;
    let contact = Contact {
        starts_at_s: t,
        ends_at_s: t.next_up(),
    };
    let controls = Controls {
        max_step_s: t.next_up() - t,
        time_tolerance_s: 1e-12,
    };
    let a = solve_sampled(contact, controls, POLICY, &clocks(), |epoch| {
        Ok::<_, ()>((5., if epoch == t { Some(100.) } else { None }))
    })
    .unwrap();
    assert_eq!(a.evaluation_count, 2);
    assert!(matches!(
        contact.grid(Controls {
            max_step_s: 1e-10,
            ..controls
        }),
        Err(Error::Controls)
    ));
}
