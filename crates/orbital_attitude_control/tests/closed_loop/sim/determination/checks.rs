use super::*;
use orbital_foundation_rotation::{Quaternion, Vector3};
const ID: Quaternion = Quaternion([1., 0., 0., 0.]);
fn clean(k: usize) -> Packet {
    let mut s = Source::new(0);
    s.bias = Vector3::ZERO;
    s.packet(k, ID, Vector3::ZERO, Vector3::ZERO, 0.)
}
fn compare(a: Output, b: Output, fa: &Filter, fb: &Filter) {
    assert_eq!(a.event, b.event);
    assert_eq!(a.message.valid, b.message.valid);
    assert_eq!(a.nis.map(f64::to_bits), b.nis.map(f64::to_bits));
    assert_eq!(a.bound_udeg, b.bound_udeg);
    assert_eq!(fa.fused(), fb.fused());
    let bits = |s: &State, o: Output| {
        s.q.0
            .into_iter()
            .chain(s.bias.0)
            .chain(s.p.into_iter().flatten())
            .chain(o.message.value.body_rate.0)
            .chain(o.message.value.attitude.0)
            .map(f64::to_bits)
            .collect::<Vec<_>>()
    };
    assert_eq!(bits(fa.current(), a), bits(fb.current(), b));
}
#[test]
fn replay_sign_reset_and_delayed_fusion() {
    let mut s = Source::new(23);
    let mut a = Filter::default();
    let mut b = Filter::default();
    let mut c = Filter::default();
    let mut delayed = Filter::default();
    let mut tape = Vec::new();
    for k in 0..100 {
        let mut raw = s.packet(
            k,
            rotation(AXIS, k as f64 * 0.001),
            Vector3(AXIS.0.map(|x| x * 0.001)),
            Vector3::ZERO,
            1.,
        );
        tape.push(raw);
        if k == 50 {
            a = Filter::default();
            b = Filter::default();
        }
        let x = a.tick(raw);
        if k >= 50 {
            compare(x, c.tick(raw), &a, &c);
        }
        raw.tracker.as_mut().unwrap().value = Quaternion(raw.tracker.unwrap().value.0.map(|x| -x));
        compare(x, b.tick(raw), &a, &b);
        raw.tracker = k.checked_sub(2).map(|j| Message {
            arrival: raw.now,
            ..tape[j].tracker.unwrap()
        });
        let y = delayed.tick(raw);
        if (3..50).contains(&k) {
            let mut expected = Filter::default();
            for (j, &p) in tape.iter().enumerate() {
                expected.tick(Packet {
                    tracker: p.tracker.filter(|_| j <= k - 2),
                    ..p
                });
            }
            assert_eq!(expected.current().p, delayed.current().p);
            assert_eq!(expected.current().q, delayed.current().q);
            assert!(y.message.valid);
        }
    }
}
#[test]
fn timestamps_health_and_recovery() {
    let mut f = Filter::default();
    assert!(!f.tick(clean(0)).message.valid);
    assert!(f.tick(clean(1)).message.valid);
    let mut p = clean(2);
    for (sample, arrival, event) in [
        (0, T, Event::Old),
        (T, T, Event::Old),
        (T / 2, T, Event::Malformed),
        (2 * T, 2 * T + 1, Event::Malformed),
        (2 * T, T, Event::Malformed),
        (3 * T, 3 * T, Event::Malformed),
    ] {
        p.tracker = Some(Message {
            sample,
            arrival,
            ..message(0, ID)
        });
        let mut copy = f.clone();
        let o = copy.tick(p);
        assert_eq!(o.event, event);
        assert_eq!(copy.fused(), Some(T));
        assert_eq!(o.message.valid, event == Event::Old);
    }
    for q in [[0.; 4], [f64::NAN; 4], [2., 0., 0., 0.]] {
        p.tracker = Some(message(2 * T, Quaternion(q)));
        assert!(!f.clone().tick(p).message.valid);
    }
    for k in 2..=14 {
        let mut p = clean(k);
        p.tracker = None;
        let out = f.tick(p);
        assert_eq!(out.message.valid, k <= 13 && out.bound_udeg <= 15000);
        if k == 11 {
            // The same ten lost deliveries can fail with only two fixes.
            assert!(out.bound_udeg > 15000 && !out.message.valid);
        }
    }
    let mut late = clean(15);
    late.tracker = Some(Message {
        arrival: 13 * T + 1,
        ..message(11 * T, ID)
    });
    assert_eq!(f.clone().tick(late).event, Event::Late);
    assert!(!f.tick(clean(15)).message.valid);
    assert!(f.tick(clean(16)).message.valid);
    let mut p = clean(17);
    p.end.as_mut().unwrap().value.0[0] = 0.05;
    assert!(f.clone().tick(p).message.valid);
    for bad in [0.050001, -0.051, f64::INFINITY, f64::NAN] {
        p.end.as_mut().unwrap().value.0[0] = bad;
        assert_eq!(f.clone().tick(p).event, Event::GyroBreak);
    }
    for field in 0..5 {
        let mut p = clean(17);
        match field {
            0 => p.mid = None,
            1 => p.end.as_mut().unwrap().valid = false,
            2 => p.mid.as_mut().unwrap().sample -= 1,
            3 => p.mid.as_mut().unwrap().arrival += 1,
            _ => p.end.as_mut().unwrap().sample -= 1,
        }
        let mut g = f.clone();
        assert!(!g.tick(p).message.valid);
        assert!(!g.tick(clean(18)).message.valid);
        assert!(g.tick(clean(19)).message.valid);
        assert!(g.current().p[3][3] <= f.current().p[3][3]);
    }
    for k in 17..=20 {
        let mut p = clean(k);
        p.tracker = Some(message(p.now, Quaternion([0., 1., 0., 0.])));
        let o = f.tick(p);
        assert_eq!(
            o.event,
            match k {
                17 | 18 => Event::Gated,
                19 => Event::Restart,
                _ => Event::Accepted,
            }
        );
        assert_eq!(o.message.valid, k == 20);
    }
}
#[test]
fn midpoint_kinematics() {
    for mode in 0..3 {
        let mut state = State::default();
        let mut truth;
        for k in 1..=300 {
            let t = k as f64;
            let w = match mode {
                0 => {
                    truth = rotation(AXIS, 0.00001 * t * t);
                    AXIS.0.map(|x| x * 0.00002 * (t - 0.5))
                }
                1 => {
                    truth = Motion::Harmonic.at(k * T).attitude;
                    Motion::Harmonic
                        .at(k * T - T / 2)
                        .rate_inertial_rad_s
                        .vector()
                        .0
                }
                _ => {
                    let axis = if k <= 150 { [1., 0., 0.] } else { [0., 1., 0.] };
                    truth = product(
                        rotation(Vector3([1., 0., 0.]), 0.01 * t.min(150.)),
                        rotation(Vector3([0., 1., 0.]), 0.01 * (t - 150.).max(0.)),
                    );
                    axis.map(|x| x * 0.01)
                }
            };
            state = state
                .predict::<crate::estimator::Host>(Vector3(w), Default::default())
                .unwrap();
            let trunc = if mode == 1 {
                t * 0.0002 * (std::f64::consts::TAU / 100.).powi(2) / 24.
            } else {
                0.
            };
            assert!(score::pointing(truth, state.q).1.to_radians() <= 1e-12 + trunc);
        }
    }
}
#[test]
fn split_hold() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    let mut a = start(Scenario::default());
    let mut b = a;
    let u = [0.01, -0.02, 0.003, 0.005];
    a.hold(&cfg, u, 1., 4, |_, _, _| {});
    for _ in 0..2 {
        b.hold(&cfg, u, 0.5, 2, |_, _, _| {});
    }
    let fields = |p: Plant| p.q.0.into_iter().chain(p.rate.0).chain(p.h);
    for (x, y) in fields(a).zip(fields(b)) {
        assert!((x - y).abs() <= 1e-12);
    }
}

#[test]
fn inclusive_horizon_and_failure_classes() {
    let mut f = Filter::default();
    for k in 0..=150 {
        f.tick(clean(k));
    }
    for k in 151..=163 {
        let mut p = clean(k);
        p.tracker = None;
        let out = f.tick(p);
        assert!(out.bound_udeg < 15000);
        assert_eq!(out.message.valid, k <= 162);
    }
    let mut p = clean(164);
    p.tracker.as_mut().unwrap().valid = false;
    assert_eq!(f.tick(p).event, Event::Malformed);
    assert!(!f.tick(clean(165)).message.valid);
    assert!(f.tick(clean(166)).message.valid);
    assert_eq!(f.tick(clean(165)).event, Event::GyroBreak);
    let mut g = Filter::default();
    let mut counts = [0; 3];
    for k in 0..=6 {
        let mut p = clean(k);
        if k == 2 {
            p.tracker = Some(message(0, ID));
        }
        if k == 3 {
            p.tracker = Some(Message {
                arrival: p.now,
                ..message(0, ID)
            });
        }
        if k == 4 {
            p.tracker.as_mut().unwrap().sample -= 1;
        }
        match g.tick(p).event {
            Event::Old => counts[0] += 1,
            Event::Late => counts[1] += 1,
            Event::Malformed => counts[2] += 1,
            _ => {}
        }
    }
    assert_eq!(counts, [1, 1, 1]);
}

#[test]
fn single_rejection_needs_two_new_fixes() {
    let mut f = Filter::default();
    f.tick(clean(0));
    assert!(f.tick(clean(1)).message.valid);
    let mut jump = clean(2);
    jump.tracker = Some(message(jump.now, Quaternion([0., 0., 1., 0.])));
    assert_eq!(f.tick(jump).event, Event::Gated);
    assert!(!f.tick(clean(3)).message.valid);
    assert!(f.tick(clean(4)).message.valid);
}

fn samples(k: u64, x: f64) -> Packet {
    let now = k * T;
    let end = message(now, Vector3([x, 0., 0.]));
    Packet {
        now,
        mid: (k > 0).then(|| Message {
            sample: now - T / 2,
            ..end
        }),
        end: Some(end),
        tracker: Some(message(now, Quaternion([1., 0., 0., 0.]))),
    }
}

#[test]
fn monitor_breaks_and_reseeds() {
    let model = crate::support::Case::load("acquisition_6");
    let wheels = model.wheels();
    let cfg = model.config(&wheels).unwrap();
    for mut monitor in [Monitor::default(), Monitor::wheels(&cfg, Vector3([1.; 3]))] {
        for fault in 0..7 {
            let mut f = Filter::default();
            monitor.reset();
            for k in 0..=4 {
                let mut p = samples(k, if k >= 3 { 0.001 } else { 0. });
                let other = samples(k, 0.);
                let mut unit = Pair {
                    mid: other.mid,
                    end: other.end,
                };
                let mut feedback = Some(message(p.now, [0.; N]));
                if k == 2 {
                    match fault {
                        0 => {
                            unit.end = None;
                            feedback = None;
                        }
                        1 => {
                            unit.mid.as_mut().unwrap().valid = false;
                            feedback.as_mut().unwrap().valid = false;
                        }
                        2 => {
                            unit.end.as_mut().unwrap().arrival -= 1;
                            feedback.as_mut().unwrap().sample -= 1;
                        }
                        3 => {
                            unit.mid.as_mut().unwrap().value.0[0] = f64::NAN;
                            feedback.as_mut().unwrap().value[2] = f64::INFINITY;
                        }
                        4 => p.mid = None,
                        5 => p.end.as_mut().unwrap().value.0[0] = 0.051,
                        _ => p.end = None,
                    }
                }
                let (_, e) = monitor.tick(&mut f, p, unit, feedback);
                assert!(!e.alarm);
                if k == 2 {
                    assert_eq!(e.count, 0);
                }
                if k == 4 {
                    assert!(e.count > 0);
                }
            }
        }
    }
}

#[test]
fn alarm_rejects_pre_fault_fixes_and_rearms() {
    for immediate in [false, true] {
        let mut f = Filter::default();
        let mut monitor = Monitor::default();
        let rebuild = if immediate { 2 } else { 5 };
        for k in 0..=rebuild + 2 {
            let mut p = samples(
                k,
                if (2..rebuild + 2).contains(&k) {
                    0.001
                } else {
                    0.
                },
            );
            let other = samples(k, 0.);
            if (2..rebuild).contains(&k) {
                p.tracker = match k {
                    2 => None,
                    3 => Some(Message {
                        sample: p.now - 2 * T,
                        ..p.tracker.unwrap()
                    }),
                    _ => Some(Message {
                        valid: false,
                        ..p.tracker.unwrap()
                    }),
                };
            }
            let (out, e) = monitor.tick(
                &mut f,
                p,
                Pair {
                    mid: other.mid,
                    end: other.end,
                },
                None,
            );
            if !immediate && k == 3 {
                assert_eq!(out.event, Event::Old);
            }
            assert_eq!(e.alarm, k == 2 || k == rebuild + 2);
            assert_eq!(out.event == Event::GyroFault, e.alarm);
            if (2..=rebuild).contains(&k) || e.alarm {
                assert!(!out.message.valid);
            }
            if (2..rebuild).contains(&k) {
                assert!(f.fused().is_none());
            }
            if k == rebuild {
                assert_eq!(f.fused(), Some(p.now));
                assert!(f.current().p[3][3] >= 1e-6);
            }
            if k == rebuild + 1 {
                assert!(out.message.valid);
            }
        }
    }
}

#[test]
fn delayed_fix_at_alarm_epoch_rebuilds_and_replays() {
    let mut f = Filter::default();
    let mut monitor = Monitor::default();
    for k in 0..=3 {
        let mut p = samples(k, if k >= 2 { 0.001 } else { 0. });
        let reference = samples(k, 0.);
        if k == 2 {
            p.tracker = None;
        }
        if k == 3 {
            p.tracker.as_mut().unwrap().sample = 2 * T;
        }
        let (out, e) = monitor.tick(
            &mut f,
            p,
            Pair {
                mid: reference.mid,
                end: reference.end,
            },
            None,
        );
        assert_eq!(e.alarm, k == 2);
        if k == 3 {
            assert_eq!(out.event, Event::Accepted);
            assert_eq!(f.fused(), Some(2 * T));
            assert!(!out.message.valid);
            assert!((f.current().q.0[1] - 0.0005_f64.sin()).abs() < 1e-15);
        }
    }
}
