use orbital_astro_numerical::*;
use orbital_trajectory::ephemeris::{
    Clock, Ephemeris, Epoch, Instant, OrbitError, Scale, StateEphemeris,
};
use std::cell::Cell;

const INITIAL: Cartesian = Cartesian {
    position_km: [1., 0., 0.],
    velocity_km_s: [0.; 3],
};
struct Law(fn(Stage) -> Vector);
impl Dynamics for Law {
    type Error = ();
    fn acceleration(&self, s: Stage) -> Result<Vector, ()> {
        Ok(self.0(s))
    }
}
fn fixed(h: f64) -> Settings {
    Settings {
        initial_step_s: Some(h),
        max_step_s: h,
        abs_position_km: 1.,
        abs_velocity_km_s: 1.,
        retain_steps: 100,
        ..Settings::default()
    }
}

#[test]
fn stage_order_and_shared_failure() {
    let stage = Stage {
        state: INITIAL,
        model_seconds: 20.,
    };
    use core::error::Error as _;
    let failure =
        ordered::<(), _, _>(stage, None, [1], |_, _, _| Err(GravityError::ZeroRadius)).unwrap_err();
    assert_eq!(failure.to_string(), "force evaluation failed");
    assert_eq!(
        failure.source().unwrap().downcast_ref::<GravityError>(),
        Some(&GravityError::ZeroRadius)
    );
    assert_eq!(Error::Force(()).to_string(), "force evaluation failed");

    let count = Cell::new(0);
    let setup = |s: Stage| {
        assert_eq!(s, stage);
        count.set(count.get() + 1);
        Ok::<_, u8>(17)
    };
    let eval = |_, _: Stage, env: Option<&i32>| {
        if let Some(v) = env {
            assert_eq!(*v, 17);
        }
        Ok::<_, u8>([-0.; 3])
    };
    let single = ordered(stage, Some(&setup), [1], eval).unwrap();
    assert!(single[0].is_sign_negative());
    assert_eq!(count.get(), 0);
    let direct = ordered(stage, None, [1, 2], eval).unwrap();
    let shared = ordered(stage, Some(&setup), [1, 2], eval).unwrap();
    assert_eq!(count.get(), 1);
    assert!(direct[0].is_sign_negative() && shared[0].is_sign_positive());
    assert_eq!(
        ordered(stage, Some(&|_| Err(5)), [1, 2], eval),
        Err(Error::Force(5))
    );
    assert_eq!(
        ordered(stage, Some(&setup), [1, 2], |i, _, _| {
            assert_eq!(i, 1);
            Err(i)
        }),
        Err(Error::Force(1))
    );
    assert_eq!(
        ordered::<(), _, ()>(stage, None, [1e20, -1e20, 7.], |x, _, _| Ok([x; 3])),
        Ok([7.; 3])
    );
}
#[test]
fn free_motion_stops_continuation_and_partial_coverage() {
    let y = Cartesian {
        velocity_km_s: [2., -1., 0.],
        ..INITIAL
    };
    let mut arc = Cursor::new(Law(|_| [0.; 3]), y, 850000000., 10., fixed(4.), &[3., 3.]).unwrap();
    assert_eq!(arc.sample(0.), Ok(y));
    let first = arc.sample(0.125).unwrap();
    assert_eq!(arc.sample(0.125), Ok(first));
    assert_eq!(arc.stats().accepted, 1);
    assert_eq!(arc.history().unwrap().at(0.126), None);
    let end = arc.sample(5.).unwrap();
    assert!((end.position_km[0] - 11.).abs() < 1e-12);
    let stats = arc.stats();
    assert_eq!(
        (
            stats.accepted,
            stats.initial_rhs,
            stats.stage_rhs,
            stats.dense_rhs
        ),
        (2, 1, 24, 6)
    );
    let h = arc.history().unwrap();
    assert_eq!(h.at(5.), Some(end));
    assert_eq!(h.at(5_f64.next_up()), None);
    let zero = Instant {
        sec: 850000000,
        fs: 123,
    };
    let view = EarthView::eme2000(h, zero, Scale::Tdb).unwrap();
    let at = view
        .domain()
        .clock
        .split(Instant {
            fs: 1000123,
            ..zero
        })
        .unwrap();
    let state = view.state_at(at).unwrap();
    assert_eq!(state.position, view.position_at(at).unwrap());
    assert!((state.position.position_km[0] - 1.000000002).abs() < 1e-15);
    assert!(matches!(
        view.state_at(Clock::Local.split(zero).unwrap()),
        Err(OrbitError::Mismatch)
    ));
    assert!(matches!(
        view.state_at(Epoch::native(5.01).unwrap()),
        Err(OrbitError::OutsideSpan(_))
    ));
    assert!(sample_packed(&h.packed()[1..], 1.).is_none());
    assert!(sample_packed(&[0xff; ROW_BYTES], 1.).is_none());
    assert_eq!(arc.sample(4.), Err(Error::InvalidInput));
    let last = arc.sample(10.).unwrap();
    let mut whole = Cursor::new(Law(|_| [0.; 3]), y, 850000000., 10., fixed(4.), &[3.]).unwrap();
    assert_eq!(whole.sample(10.), Ok(last));
    assert_eq!(
        arc.history().unwrap().packed(),
        whole.history().unwrap().packed()
    );
}
#[test]
fn time_dependent_order() {
    // r'' = r + t, r(0)=1, r'(0)=0.
    let errors = [2, 4, 8].map(|n| {
        let h = 2. / n as f64;
        let mut arc = Cursor::new(
            Law(|s| [s.state.position_km[0] + s.model_seconds, 0., 0.]),
            INITIAL,
            0.,
            2.,
            fixed(h),
            &[],
        )
        .unwrap();
        let error = |y: Cartesian, t: f64| (y.position_km[0] - (t.exp() - t)).abs();
        let mid = error(arc.sample(h / 2.).unwrap(), h / 2.);
        (error(arc.sample(2.).unwrap(), 2.), mid)
    });
    for w in errors.windows(2) {
        assert!(
            w[0].0 / w[1].0 > 100. && w[0].1 / w[1].1 > 100.,
            "{errors:?}"
        );
    }
}
#[test]
fn kepler_states_and_dense_slopes() {
    let mu: f64 = 398600.4418;
    let a: f64 = 7000.;
    let n = (mu / a.powi(3)).sqrt();
    for e in [0., 0.1, 0.7] {
        let exact = |t: f64| {
            let mut u = n * t;
            for _ in 0..15 {
                u -= (u - e * u.sin() - n * t) / (1. - e * u.cos());
            }
            let (s, c) = u.sin_cos();
            let b = a * (1. - e * e).sqrt();
            let rate = n / (1. - e * c);
            [a * (c - e), b * s, 0., -a * s * rate, b * c * rate, 0.]
        };
        let gravity = Gravity {
            mu_km3_s2: mu,
            zonal: None,
        };
        let settings = Settings {
            abs_position_km: 1e-10,
            abs_velocity_km_s: 1e-13,
            rel: 1e-14,
            initial_step_s: Some(900.),
            max_step_s: 900.,
            retain_steps: 2000,
            ..Settings::default()
        };
        let mut arc = Cursor::new(gravity, exact(0.).into(), 0., 3600., settings, &[]).unwrap();
        arc.sample(3600.).unwrap();
        let stats = arc.stats();
        assert!(stats.rejected > 0);
        assert_eq!(stats.stage_rhs, 12 * stats.accepted + 11 * stats.rejected);
        let h = arc.history().unwrap();
        for t in [0., 1.23, 50., 517., 2090., 3600.] {
            let y = h.at(t).unwrap();
            let expected = exact(t);
            for i in 0..3 {
                assert!((y.position_km[i] - expected[i]).abs() < 1e-6);
                assert!((y.velocity_km_s[i] - expected[i + 3]).abs() < 1e-9);
                if t > 0. && t < 3600. {
                    let r = |t: f64| h.at(t).unwrap().position_km[i];
                    assert!(
                        ((r(t + 0.001) - r(t - 0.001)) / 0.002 - y.velocity_km_s[i]).abs() < 1e-8
                    );
                }
            }
        }
        for row in h.packed().as_chunks::<ROW_BYTES>().0 {
            let word = |i: usize| f64::from_le_bytes(row[8 * i..8 * i + 8].try_into().unwrap());
            let dt = word(1) - word(0);
            for end in [false, true] {
                let t = word(usize::from(end));
                let state = h.at(t).unwrap();
                let acc = gravity
                    .acceleration(Stage {
                        model_seconds: t,
                        state,
                    })
                    .unwrap();
                for (j, want) in state.velocity_km_s.into_iter().chain(acc).enumerate() {
                    let i = 2 + 24 * (j / 3) + j % 3;
                    let slope = if end {
                        word(i + 3) - word(i + 6) - word(i + 9)
                    } else {
                        word(i + 3) + word(i + 6)
                    };
                    assert!((slope / dt - want).abs() < 1e-10);
                }
            }
        }
    }
}
#[test]
fn typed_exhaustion() {
    for (max_steps, retain_steps, want) in [
        (1, 1, Error::MaxStepsExceeded),
        (2, 1, Error::RetainedStepLimit),
    ] {
        let mut arc = Cursor::new(
            Law(|_| [0.; 3]),
            INITIAL,
            0.,
            2.,
            Settings {
                max_steps,
                retain_steps,
                ..fixed(1.)
            },
            &[],
        )
        .unwrap();
        assert_eq!(arc.sample(2.), Err(want));
    }
}

struct Switch(fn(f64) -> Vector);
impl Dynamics for Switch {
    type Error = ();
    fn acceleration(&self, _: Stage) -> Result<Vector, ()> {
        Ok([0.; 3])
    }
    fn switching_margins(&self, s: Stage) -> Result<Option<Vector>, ()> {
        Ok(Some(self.0(s.model_seconds)))
    }
}

#[test]
fn continuous_switch_retries_to_first_nested_root_and_keeps_hard_stop() {
    let law = Switch(|t| [-1., (t - 104.) * (t - 106.), 100.]);
    let mut c = Cursor::new(law, INITIAL, 100., 12., fixed(10.), &[10.]).unwrap();
    c.sample(1.).unwrap();
    assert!(
        (f64::from_le_bytes(c.history().unwrap().packed()[8..16].try_into().unwrap()) - 4.).abs()
            < 1e-6
    );
    assert_eq!(c.stats().stage_rhs, 24);
    assert_eq!(c.stats().dense_rhs, 9);
    assert_eq!(c.stats().rejected, 0);
    c.sample(12.).unwrap();
    let ends: Vec<_> = c
        .history()
        .unwrap()
        .packed()
        .as_chunks::<ROW_BYTES>()
        .0
        .iter()
        .map(|r| f64::from_le_bytes(r[8..16].try_into().unwrap()))
        .collect();
    assert!(ends.contains(&10.));
    assert!(ends.iter().any(|t| (t - 6.).abs() < 1e-6));
    assert_eq!(c.stats().initial_rhs, 1);
}

#[test]
fn near_endpoint_and_empty_interior_probe_are_charged_without_restart() {
    for law in [
        Switch(|t| [t - 1e-6, 1., 2.]),
        Switch(|t| [-1., (t - 5.).powi(2) + 1., 100.]),
    ] {
        let mut c = Cursor::new(law, INITIAL, 0., 10., fixed(10.), &[]).unwrap();
        c.sample(10.).unwrap();
        assert_eq!(c.stats().stage_rhs, 12);
        assert_eq!(c.stats().dense_rhs, 6);
        assert_eq!(c.stats().accepted, 1);
    }
}
