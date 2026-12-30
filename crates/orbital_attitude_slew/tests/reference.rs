use orbital_attitude_control::*;
use orbital_attitude_slew::*;
use orbital_foundation_rotation::{RadPerSec, Reference};
use std::f64::consts::FRAC_1_SQRT_2 as H;

// A quarter turn about X puts body Y on inertial Z. The subsequent turn
// about inertial Z preserves this alignment for the entire maneuver.
const START: Quaternion = Quaternion([H, H, 0., 0.]);
fn slew(sign: f64, speed: f64) -> Transition {
    let vehicle = orbital_attitude_slew::Vehicle::new(
        Caps {
            rate: 4.,
            accel: 1.,
        },
        1.,
        None,
    )
    .unwrap();
    let start = Endpoint {
        epoch_s: 100.,
        attitude: Q::checked(START).unwrap(),
        rate_inertial_deg_s: V([0., 0., sign * speed]),
    };
    let end = Endpoint {
        epoch_s: 140.,
        attitude: Q::checked(Quaternion([0.5, 0.5, sign * 0.5, sign * 0.5])).unwrap(),
        ..start
    };
    plan(&vehicle, start, end, Hold::BeforeSlew, &[])
        .unwrap()
        .transition
}

fn tick(reference: &Reference) -> Result<V, TickError> {
    let axes = [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]];
    let wheels = axes.map(|v| Wheel {
        axis_body: V(v),
        capacity_nms: 2.,
        rated_nm: 1.,
        rotor_kg_m2: 0.,
        curve: &[],
    });
    let rows = axes.map(V);
    let config = Config::new(
        Spec {
            vehicle: orbital_attitude_vehicle::Vehicle {
                inertia_kg_m2: axes,
                wheels: &wheels,
            },
            period_s: 1.,
            gains: Some(Gains {
                omega_n: 0.2,
                zeta: 1.,
            }),
            allocation: Allocation { rows_body: &rows },
        },
        Capacity {
            wheels: 3,
            curve_points: 0,
        },
    )
    .unwrap();
    let estimate = Estimate {
        attitude: START,
        body_rate: V::ZERO,
    };
    let mut command = V::ZERO;
    let held = Held {
        command_nm: &mut command,
        predicted_reaction_nm: &mut V([0.; 3]),
        requested_nm: &mut [0.; 3],
        limited_nm: &mut [0.; 3],
        clips: &mut [Clips::default(); 3],
        trace: None,
    };
    prepare(
        &config,
        &estimate,
        Demand::Track(reference),
        &[0.; 3],
        Interval {
            elapsed_s: 0.,
            hold_s: 1.,
        },
        held,
    )?
    .evaluate(&mut [Staged::default(); 3])?;
    Ok(command)
}

fn close(actual: V, expected: V) {
    for (x, y) in actual.0.into_iter().zip(expected.0) {
        assert!((x - y).abs() < 1e-14, "{actual:?} vs {expected:?}");
    }
}

#[test]
fn spatial_derivatives_drive_body_axis_tracking() {
    for sign in [-1., 1.] {
        let t = slew(sign, 1.);
        // The one-second brake and ramp each cover half a degree.
        // The four-second acceleration and deceleration each cover eight.
        for (dt, angle, speed, accel) in [
            (13.75, 2.5, 2., 1.),
            (24.875, 45., 4., 0.),
            (36., 87.5, 2., -1.),
        ] {
            let epoch = t.origin_s + dt;
            let r = t.reference_at(epoch).unwrap();
            let w = (sign * speed).to_radians();
            let a = (sign * accel).to_radians();
            close(r.rate_inertial_rad_s.vector(), V([0., 0., w]));
            close(r.acceleration_inertial_rad_s2.vector(), V([0., 0., a]));
            // Unit inertia, zero measured rate and zero momentum leave
            // only the spatial acceleration (now along body Y) and PD.
            let error = (sign * angle / 2.).to_radians().sin();
            let expected = a + 0.08 * error + 0.4 * w;
            close(tick(&r).unwrap(), V([0., expected, 0.]));
            let wrong = Reference {
                rate_inertial_rad_s: RadPerSec::new(
                    t.at_epoch(epoch).unwrap().rate_inertial_deg_s.vector(),
                ),
                ..r
            };
            assert!((tick(&wrong).unwrap().0[1] - expected).abs() > 0.5);
        }
    }
}

fn words(r: Reference) -> [u64; 10] {
    let [w, x, y, z] = r.attitude.0;
    let [u, v, s] = r.rate_inertial_rad_s.vector().0;
    let [a, b, c] = r.acceleration_inertial_rad_s2.vector().0;
    [w, x, y, z, u, v, s, a, b, c].map(f64::to_bits)
}

#[test]
fn right_sided_rows_and_clamping() {
    for sign in [-1., 1.] {
        let t = slew(sign, 1.);
        for (i, phase) in t.phases.iter().enumerate() {
            let join = t.origin_s + phase.start_s;
            for at in [join.next_down(), join, join.next_up()] {
                let d = t.at_epoch(at).unwrap();
                let owner = if at < join && i > 0 {
                    &t.phases[i - 1]
                } else {
                    phase
                };
                assert_eq!(d.acceleration_inertial_deg_s2.vector(), owner.acceleration);
                let r = t.reference_at(at).unwrap();
                let [w, x, y, z] = d.attitude.quaternion().0;
                let [u, v, s] = d.rate_inertial_deg_s.vector().0.map(f64::to_radians);
                let [a, b, c] = d
                    .acceleration_inertial_deg_s2
                    .vector()
                    .0
                    .map(f64::to_radians);
                let row = decode_reference([w, x, y, z, u, v, s, a, b, c]);
                assert_eq!(words(r), words(row));
                assert_eq!(tick(&r), tick(&row));
            }
            assert_eq!(
                t.at_epoch(join).unwrap().rate_inertial_deg_s.vector(),
                phase.rate
            );
        }
        let sample = |t0| words(t.reference_at(t0).unwrap());
        assert_eq!(sample(-1.), sample(100.));
        assert_eq!(sample(140.), sample(141.));
        assert_eq!(
            t.at_epoch(140.).unwrap().rate_inertial_deg_s.vector(),
            V([0., 0., sign])
        );
        for at in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
            assert_eq!(t.at_epoch(at), Err(Error::Arithmetic));
            assert_eq!(t.reference_at(at), Err(Error::Arithmetic));
        }
    }
    let mut rest = slew(1., 0.);
    let last = rest.phases.last_mut().unwrap();
    assert_eq!(last.start_s, last.end_s);
    last.acceleration = V([1., 0., 0.]);
    assert_eq!(
        rest.at_epoch(140.)
            .unwrap()
            .acceleration_inertial_deg_s2
            .vector(),
        V([1., 0., 0.])
    );
    rest.phases.clear();
    assert_eq!(rest.at_epoch(100.), Err(Error::Arithmetic));
    assert_eq!(rest.reference_at(100.), Err(Error::Arithmetic));
}

#[test]
fn raw_rows_reach_control_validation_in_order() {
    let mut row = [2., 0., 0., 0., f64::NAN, -0., 0., f64::INFINITY, 0., 0.];
    for (index, error) in [
        (0, TickError::ReferenceAttitude),
        (4, TickError::ReferenceRate),
        (7, TickError::ReferenceAcceleration),
    ] {
        let reference = decode_reference(row);
        assert_eq!(words(reference), row.map(f64::to_bits));
        assert_eq!(tick(&reference), Err(error));
        row[index] = if index == 0 { 1. } else { 0. };
    }
}

#[test]
fn half_turn_keeps_the_selected_cover_and_all_spatial_components() {
    let vehicle = orbital_attitude_slew::Vehicle::new(
        Caps {
            rate: 4.,
            accel: 1.,
        },
        0.,
        None,
    )
    .unwrap();
    let start = Endpoint {
        epoch_s: 0.,
        attitude: Q::checked(Quaternion([1., 0., 0., 0.])).unwrap(),
        rate_inertial_deg_s: V::ZERO,
    };
    for sign in [-1., 1.] {
        // At exactly pi the planner keeps the supplied vector sign.
        let axis = V([2. / 3., -2. / 3., 1. / 3.]).scale(sign);
        let [x, y, z] = axis.0;
        let end = Endpoint {
            epoch_s: 60.,
            attitude: Q::checked(Quaternion([0., x, y, z])).unwrap(),
            ..start
        };
        let t = direct(&vehicle, start, end, Hold::Terminal).unwrap();
        let r = t.reference_at(2.).unwrap();
        close(
            r.rate_inertial_rad_s.vector(),
            axis.scale(2_f64.to_radians()),
        );
        close(
            r.acceleration_inertial_rad_s2.vector(),
            axis.scale(1_f64.to_radians()),
        );
        let finish = t.reference_at(60.).unwrap();
        let [_, u, v, w] = finish.attitude.0;
        close(V([u, v, w]), axis);
    }
}
