use orbital_attitude_envelope::Binding;
use orbital_attitude_slew::*;
use orbital_attitude_vehicle::{Allocation, Error as HardwareError, Vehicle as Hardware, Wheel};

const X: V = V([1., 0., 0.]);
const Y: V = V([0., 1., 0.]);
const Z: V = V([0., 0., 1.]);
const J: [[f64; 3]; 3] = [[2., 0.125, 0.], [0.125, 3., 0.], [0., 0., 4.]];
const AXES: [V; 4] = [
    V([0.6, 0., 0.8]),
    V([-0.6, 0., 0.8]),
    V([0., 0.6, 0.8]),
    V([0., -0.6, 0.8]),
];
// Ground Allocation.prepare, retaining the Gram inverse rounding.
const R: f64 = 0.8333333333333333;
const S: f64 = 0.31249999999999994;
const ROWS: [V; 4] = [V([R, 0., S]), V([-R, 0., S]), V([0., R, S]), V([0., -R, S])];
const H: [f64; 4] = [0.03125, 0.015625, -0.015625, -0.015625];

fn wheel(axis_body: V) -> Wheel<'static> {
    Wheel {
        axis_body,
        capacity_nms: 0.2,
        rated_nm: 0.1,
        rotor_kg_m2: 0.,
        curve: &[],
    }
}
fn prepare(
    j: [[f64; 3]; 3],
    wheels: &[Wheel],
    rows: &[V],
    initial: &[f64],
) -> Result<Vehicle, Error> {
    Vehicle::new(
        Caps {
            rate: 4.,
            accel: 1.,
        },
        1.,
        Some(WheelPlan::Array {
            hardware: Hardware {
                inertia_kg_m2: j,
                wheels,
            },
            allocation: Allocation { rows_body: rows },
            momentum_headroom: 0.1,
            torque_headroom: 0.2,
            initial_wheels_nms: initial,
        }),
    )
}
fn pose(angle: f64, epoch_s: f64) -> Endpoint {
    let h = angle * std::f64::consts::PI / 360.;
    Endpoint {
        epoch_s,
        attitude: Q::checked(Quaternion([h.cos(), 0., 0., h.sin()])).unwrap(),
        rate_inertial_deg_s: V::ZERO,
    }
}
fn crossing(v: &Vehicle, time: f64) -> Result<Plan, Error> {
    plan(
        v,
        pose(-45., 0.),
        pose(45., time),
        Hold::BeforeSlew,
        &[Cone::new("sensor", X, Some(X), 10., 180.)?],
    )
}

fn compare(row: &str, values: &[f64]) {
    let numbers: Vec<f64> = row.split_whitespace().map(|x| x.parse().unwrap()).collect();
    assert_eq!(numbers.len(), values.len());
    for (&expected, &actual) in numbers.iter().zip(values) {
        if cfg!(all(target_os = "macos", target_arch = "aarch64")) {
            assert_eq!(
                actual.to_bits(),
                expected.to_bits(),
                "{actual:?} vs {expected:?} in {row}"
            );
        } else {
            assert!((expected - actual).abs() <= 1e-12 + 1e-12 * expected.abs());
        }
    }
}

// Motion.Agility.new → AgilityCases.plan with the supplied rows, inertia,
// reserves and initial state. Compare both repaired legs, including the
// stored bounds that depend on departure H and the original null bias.
fn ground(axes: &[V], rows: &[V], h: &[f64], ratings: &[f64], fixture: &str) {
    for a in axes {
        assert_eq!(*a, a.scale(1. / a.dot(*a).sqrt()));
    }
    let wheels: Vec<_> = axes
        .iter()
        .copied()
        .zip(ratings)
        .map(|(a, &rated_nm)| Wheel {
            rated_nm,
            ..wheel(a)
        })
        .collect();
    let v = prepare(J, &wheels, rows, h).unwrap();
    let p = crossing(&v, 150.).unwrap();
    let t = p.transition;
    let m = t.momentum.unwrap();
    let search = p.search.unwrap();
    assert_eq!(search.tried, 40);
    let route = search.best.unwrap();
    let mut lines = fixture.lines();
    let mut first = vec![t.required_s, p.fixed_required_s, route.margin_deg];
    first.extend(m.total_inertial_nms.0);
    first.extend(m.initial_wheels_nms.as_slice());
    first.extend(m.final_wheels_nms.as_slice());
    compare(lines.next().unwrap(), &first);
    for phase in t.phases {
        let (name, data) = lines.next().unwrap().split_once(' ').unwrap();
        assert_eq!(
            name,
            match phase.kind {
                Kind::Brake => "brake",
                Kind::Ramp => "ramp_to_tracking",
                Kind::Hold => "hold",
                Kind::Settle => "settle",
                Kind::Accelerate => "slew_accelerate",
                Kind::Cruise => "slew_cruise",
                Kind::Decelerate => "slew_decelerate",
            }
        );
        let mut numbers = vec![
            phase.leg.map_or(0, |i| i + 1) as f64,
            phase.start_s,
            phase.end_s,
        ];
        numbers.extend(phase.q.quaternion().0);
        numbers.extend(phase.rate.0);
        numbers.extend(phase.acceleration.0);
        compare(data, &numbers);
    }
    let label = |b| match b {
        Binding::DeclaredRate => "declared_rate_cap".into(),
        Binding::DeclaredAccel => "declared_accel_cap".into(),
        Binding::Motor(i) => format!("motor_torque:{}", v.motor_wheel(i).unwrap() + 1),
        Binding::Projection(i) => format!("wheel_momentum:{}", i + 1),
    };
    for leg in route.legs {
        let mut fields = lines.next().unwrap().splitn(3, ' ');
        let (axis, ms) = match leg.evidence {
            Evidence::Stored(axis, r, ms) => {
                assert_eq!(fields.next().unwrap(), label(r.rate_binding));
                assert_eq!(fields.next().unwrap(), label(r.accel_binding));
                (axis, ms)
            }
            Evidence::Directional(axis, r) => {
                assert_eq!((r.rate_binding, r.accel_binding), (0, 0));
                assert_eq!(fields.next(), Some("declared_rate_cap"));
                assert_eq!(fields.next(), Some("declared_accel_cap"));
                let peak = r.rate.min((leg.arc.degrees * r.accel).sqrt());
                let margins = rows
                    .iter()
                    .zip(h)
                    .zip(ratings)
                    .map(|((&row, &b), &rated_nm)| {
                        let c =
                            V(J.map(|j| V(j).dot(row))).dot(axis) * (std::f64::consts::PI / 180.);
                        (
                            0.2 * 0.9 - b.abs().max((b - c * peak).abs()),
                            rated_nm * 0.8 - c.abs() * r.accel,
                        )
                    })
                    .collect();
                (axis, margins)
            }
            Evidence::Declared => panic!("missing sizing"),
        };
        let mut values = vec![leg.caps.rate, leg.caps.accel];
        values.extend(axis.0);
        values.extend(ms.iter().map(|m| m.0));
        values.extend(ms.iter().map(|m| m.1));
        compare(fields.next().unwrap(), &values);
    }
    assert_eq!(lines.next(), None);
}

#[test]
fn matched_ground_detours() {
    // Wheels 1 and 5 share a row. Ground binds the weaker fifth motor
    // on leg one, while the first wheel retains its own positive margin.
    let shared = V([0.4761904761904761, 0., 0.1785714285714286]);
    ground(
        &[AXES[0], AXES[1], AXES[2], AXES[3], AXES[0]],
        &[
            shared,
            V([-0.7142857142857142, 0., 0.3571428571428571]),
            V([
                -0.11904761904761901,
                0.8333333333333334,
                0.26785714285714285,
            ]),
            V([
                -0.11904761904761901,
                -0.8333333333333334,
                0.26785714285714285,
            ]),
            shared,
        ],
        &[0.015625, 0.015625, -0.015625, -0.015625, 0.015625],
        &[0.02, 0.1, 0.1, 0.1, 0.01],
        include_str!("arrays/coax.txt"),
    );
    ground(
        &AXES,
        &ROWS,
        &H,
        &[0.1; 4],
        include_str!("arrays/stored.txt"),
    );
    ground(
        &AXES,
        &ROWS,
        &H,
        &[0.02; 4],
        include_str!("arrays/motor.txt"),
    );
    ground(
        &AXES,
        &ROWS,
        &[0.03125, 0.03125, -0.03125, -0.03125],
        &[0.1; 4],
        include_str!("arrays/null.txt"),
    );
    ground(
        &[X, V([0.6, 0.8, 0.]), Z],
        &[V([1., -0.75, 0.]), Y.scale(1.25), Z],
        &H[..3],
        &[0.1; 3],
        include_str!("arrays/unique.txt"),
    );
}
#[test]
fn null_bias_is_not_total_momentum() {
    let mut w = AXES.map(wheel);
    let bound = 0.2 * 0.9;
    let build = |h: &[f64]| prepare(J, &w, &ROWS, h);
    let zero = build(&[0.; 4]).unwrap();
    let biased = build(&[0.125, 0.125, -0.125, -0.125]).unwrap();
    let direct_z = |v: &Vehicle| direct(v, pose(0., 0.), pose(90., 150.), Hold::Terminal).unwrap();
    let (a, b) = (direct_z(&zero), direct_z(&biased));
    assert_eq!(
        a.momentum.unwrap().total_inertial_nms,
        b.momentum.unwrap().total_inertial_nms
    );
    assert!(b.direct_caps.rate < a.direct_caps.rate);
    assert_eq!(
        build(&[bound, bound, -bound, -bound]).err(),
        Some(Error::NullBias(0))
    );
    let a = build(&[0.03125, -0.03125, 0., 0.]).unwrap();
    let b = build(&[0.0625, 0., -0.03125, -0.03125]).unwrap();
    let (a, b) = (direct_z(&a), direct_z(&b));
    assert_eq!(
        a.momentum.unwrap().total_inertial_nms,
        b.momentum.unwrap().total_inertial_nms
    );
    let (Evidence::Stored(_, _, ma), Evidence::Stored(_, _, mb)) =
        (a.direct_evidence, b.direct_evidence)
    else {
        panic!()
    };
    assert_ne!(ma[0].0, mb[0].0);
    // The first rotor fits at rest but its null component exceeds its reserve.
    w[0].capacity_nms = 0.1;
    let initial = [0., 0.15, -0.15, -0.15];
    let total = V([-0.09, 0., -0.12]);
    let bias = [0.1125, 0.1125, -0.1125, -0.1125];
    for angle in [0_f64, 15.] {
        let (s, c) = angle.to_radians().sin_cos();
        let body = V([c * total.0[0], -s * total.0[0], total.0[2]]);
        for i in 0..4 {
            let h = bias[i] + ROWS[i].dot(body);
            if angle == 0. {
                assert!((initial[i] - h).abs() < 1e-15);
            }
            assert!(h.abs() <= 0.9 * w[i].capacity_nms + 1e-12);
        }
    }
    assert_eq!(
        prepare(J, &w, &ROWS, &initial).err(),
        Some(Error::NullBias(0))
    );
}
#[test]
fn rejects_bad_hardware_and_windows() {
    let mut w = AXES.map(wheel);
    let v = prepare(J, &w, &ROWS, &H).unwrap();
    assert!(matches!(
        crossing(&v, 28.),
        Err(Error::NoDetourWithinWindow { .. })
    ));
    let spin = Endpoint {
        rate_inertial_deg_s: X,
        ..pose(0., 0.)
    };
    assert_eq!(
        direct(&v, spin, pose(90., 150.), Hold::Terminal).unwrap_err(),
        Error::EndpointRateWithWheels
    );
    assert_eq!(
        prepare(J, &w, &ROWS[..3], &H).err(),
        Some(Error::Hardware(HardwareError::Allocation(3)))
    );
    assert_eq!(
        prepare(J, &w, &ROWS, &H[..3]).err(),
        Some(Error::WheelCount)
    );
    assert_eq!(
        prepare(J, &w[..2], &ROWS[..2], &H[..2]).err(),
        Some(Error::WheelCount)
    );
    assert_eq!(
        prepare(J, &w, &ROWS, &[f64::NAN; 4]).err(),
        Some(Error::Arithmetic)
    );
    assert_eq!(
        prepare(J, &w, &ROWS, &[0.201; 4]).err(),
        Some(Error::Capacity)
    );
    assert_eq!(
        prepare(J, &[wheel(X); 4], &ROWS, &H).err(),
        Some(Error::Hardware(HardwareError::TrackingAxes))
    );
    w[3].curve = &[(0., 0.1), (20., 0.05)];
    assert_eq!(
        prepare(J, &w, &ROWS, &H).err(),
        Some(Error::Hardware(HardwareError::Curve(3)))
    );
    w[3].rotor_kg_m2 = 0.01;
    assert_eq!(
        prepare(J, &w, &ROWS, &H).err(),
        Some(Error::UnsupportedCurve(3))
    );
}
#[test]
fn conditioning_and_initial_reconstruction() {
    for (s, ok) in [(2.12e-5_f64, true), (2.11e-5, false)] {
        let c = (1. - s * s).sqrt();
        let wheels = [X, Y, V([c, 0., s])].map(wheel);
        let rows = [V([1., 0., -c / s]), Y, Z.scale(1. / s)];
        let result = prepare(J, &wheels, &rows, &H[..3]);
        if ok {
            let v = result.unwrap();
            direct(&v, pose(30., 0.), pose(30., 10.), Hold::Terminal).unwrap();
        } else {
            assert_eq!(
                result.err(),
                Some(Error::Hardware(HardwareError::TrackingAxes))
            );
        }
    }
    let wheels = [X, Y, Z].map(wheel);
    // Within allocation tolerance but fails to reproduce the initial state.
    let rows = [X.scale(1. + 4e-14), Y, Z];
    orbital_attitude_vehicle::check_allocation(&wheels, Allocation { rows_body: &rows }).unwrap();
    assert_eq!(
        prepare(J, &wheels, &rows, &H[..3]).err(),
        Some(Error::Arithmetic)
    );
    let mut j = J;
    j[0][1] += 1e-13;
    assert!(!orbital_attitude_vehicle::physical(j));
    prepare(j, &wheels, &[X, Y, Z], &H[..3]).unwrap();
    j[0][1] += 1e-10;
    assert_eq!(
        prepare(j, &wheels, &[X, Y, Z], &H[..3]).err(),
        Some(Error::Inertia)
    );
}

#[test]
fn rest_limits_follow_endpoint_rates_and_mirror_order_is_stable() {
    let mut wheels = [X, Y, Z].map(wheel);
    for (h, smaller) in [(0.19, false), (0.15, true)] {
        if smaller {
            wheels[1].capacity_nms = 0.1;
        }
        let v = prepare(J, &wheels, &[X, Y, Z], &[h, 0., 0.]).unwrap();
        let a = pose(0., 0.);
        let b = pose(90., 150.);
        assert_eq!(
            direct(
                &v,
                Endpoint {
                    rate_inertial_deg_s: Z,
                    ..a
                },
                b,
                Hold::Terminal
            )
            .unwrap_err(),
            Error::EndpointRateWithWheels
        );
        assert_eq!(
            direct(&v, a, b, Hold::Terminal).unwrap_err(),
            Error::Capacity
        );
    }
    let v = prepare(J, &AXES.map(wheel), &ROWS, &[0.; 4]).unwrap();
    assert_eq!(
        crossing(&v, 150.)
            .unwrap()
            .search
            .unwrap()
            .best
            .unwrap()
            .index
            % 2,
        0
    );
}
