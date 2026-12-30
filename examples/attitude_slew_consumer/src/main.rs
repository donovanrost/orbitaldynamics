use orbital_attitude_slew::*;
use std::f64::consts::FRAC_1_SQRT_2 as H;

fn main() -> Result<(), Error> {
    let caps = Caps {
        rate: 4.,
        accel: 1.,
    };
    let (x, y, z) = (2., 3., 4.);
    let rotors = [V([1., 0., 0.]), V([0., 1., 0.]), V([0., 0., 1.])].map(|axis_body| {
        orbital_attitude_vehicle::Wheel {
            axis_body,
            capacity_nms: 0.2,
            rated_nm: 0.1,
            rotor_kg_m2: 0.,
            curve: &[],
        }
    });
    let hardware = orbital_attitude_vehicle::Vehicle {
        inertia_kg_m2: [[x, 0., 0.], [0., y, 0.], [0., 0., z]],
        wheels: &rotors,
    };
    let wheels = |total_inertial_nms| WheelPlan::BodyTriad {
        hardware,
        momentum_headroom: 0.1,
        torque_headroom: 0.2,
        total_inertial_nms,
    };
    let vehicle = Vehicle::new(caps, 1., Some(wheels(V::ZERO)))?;
    let mount = Q::checked(Quaternion([H, 0., -H, 0.])).unwrap();
    let roll = V([0., 0., -1.]);
    let x = V([1., 0., 0.]);
    let cones = [Cone::new("sun", x, Some(x), 10., 180.)?];
    let start = Endpoint {
        attitude: attitude_for(V([1., -1., 0.]), roll, mount)?,
        epoch_s: 0.,
        rate_inertial_deg_s: V::ZERO,
    };
    for (id, look, time) in [
        ("near", V([0., -1., 0.]), 60.),
        ("crossing", V([1., 1., 0.]), 150.),
    ] {
        let end = Endpoint {
            attitude: attitude_for(look, roll, mount)?,
            epoch_s: time,
            ..start
        };
        let result = plan(&vehicle, start, end, Hold::BeforeSlew, &cones)?;
        let t = &result.transition;
        let mid = t.pointing_at(time - t.required_s / 2., x)?;
        assert!(t.pointing_at(time, x)?.dot(look) > 0.999999999999 * look.dot(look).sqrt());
        println!(
            "{id} requires {} s, midpoint {mid:?}, {:?}",
            t.required_s, result.clearance
        );
        if id == "near" {
            assert!(result.search.is_none());
            let rows = rotors.map(|w| w.axis_body);
            track(
                t,
                hardware,
                orbital_attitude_vehicle::Allocation { rows_body: &rows },
                &[0.; 3],
                start.attitude,
            )?;
            continue;
        }
        let block = result.obstruction.unwrap();
        assert!(block.travel_deg > 44. && block.travel_deg < 46. && block.margin_deg < -9.);
        assert_eq!(result.search.unwrap().tried, 40);
        assert!(matches!(
            plan(
                &vehicle,
                start,
                Endpoint {
                    epoch_s: 30.,
                    ..end
                },
                Hold::BeforeSlew,
                &cones
            ),
            Err(Error::InsufficientTime { .. })
        ));
        let full = Vehicle::new(caps, 1., Some(wheels(V([0., 0., 0.19]))))?;
        assert!(matches!(
            plan(&full, start, end, Hold::BeforeSlew, &cones),
            Err(Error::Capacity)
        ));
    }
    pyramid(caps)
}

// A fixed estimate at the departure pose, independent of the sampled command.
fn track<const N: usize>(
    t: &Transition,
    vehicle: orbital_attitude_vehicle::Vehicle,
    allocation: orbital_attitude_vehicle::Allocation,
    initial: &[f64; N],
    departure: Q,
) -> Result<(), Error> {
    use orbital_attitude_control::*;
    let phase = t
        .phases
        .iter()
        .find(|p| p.kind == Kind::Accelerate)
        .unwrap();
    let reference = t.reference_at(t.origin_s + (phase.start_s + phase.end_s) / 2.)?;
    assert_ne!(reference.rate_inertial_rad_s.vector(), V::ZERO);
    assert_ne!(reference.acceleration_inertial_rad_s2.vector(), V::ZERO);
    let config = Config::new(
        Spec {
            vehicle,
            allocation,
            period_s: 1.,
            gains: Some(Gains {
                omega_n: 0.2,
                zeta: 1.,
            }),
        },
        Capacity {
            wheels: N,
            curve_points: 0,
        },
    )
    .unwrap();
    let estimate = Estimate {
        attitude: departure.quaternion(),
        body_rate: V::ZERO,
    };
    let mut command = V::ZERO;
    let held = Held {
        command_nm: &mut command,
        predicted_reaction_nm: &mut V([0.; 3]),
        requested_nm: &mut [0.; N],
        limited_nm: &mut [0.; N],
        clips: &mut [Clips::default(); N],
        trace: None,
    };
    prepare(
        &config,
        &estimate,
        Demand::Track(&reference),
        initial,
        Interval {
            elapsed_s: 0.,
            hold_s: 1.,
        },
        held,
    )
    .unwrap()
    .evaluate(&mut [Staged::default(); N])
    .unwrap();
    assert_ne!(command, V::ZERO);
    Ok(())
}

fn pyramid(caps: Caps) -> Result<(), Error> {
    use orbital_attitude_simulation as sim;
    use orbital_attitude_vehicle::{Allocation, Wheel};
    let axes = [
        V([0.6, 0., 0.8]),
        V([-0.6, 0., 0.8]),
        V([0., 0.6, 0.8]),
        V([0., -0.6, 0.8]),
    ];
    let wheels = axes.map(|axis_body| Wheel {
        axis_body,
        capacity_nms: 0.2,
        rated_nm: 0.1,
        rotor_kg_m2: 0.,
        curve: &[],
    });
    let hardware = orbital_attitude_vehicle::Vehicle {
        inertia_kg_m2: [[2., 0.125, 0.], [0.125, 3., 0.], [0., 0., 4.]],
        wheels: &wheels,
    };
    // Opposed pairs make A Aᵀ diagonal. Each row is aᵢᵀ (A Aᵀ)⁻¹.
    let gram: [f64; 3] = std::array::from_fn(|k| axes.iter().map(|a| a.0[k] * a.0[k]).sum());
    let rows = axes.map(|a| V(std::array::from_fn(|k| a.0[k] * (1. / gram[k]))));
    let allocation = Allocation { rows_body: &rows };
    let initial = [0.03125, 0.015625, -0.015625, -0.015625];
    let torque_headroom = 0.2;
    let build = |hardware, initial_wheels_nms: &[f64]| {
        Vehicle::new(
            caps,
            1.,
            Some(WheelPlan::Array {
                hardware,
                allocation,
                momentum_headroom: 0.1,
                torque_headroom,
                initial_wheels_nms,
            }),
        )
    };
    // Zero net momentum can still exhaust the reserved capacity.
    let full = 0.9 * wheels[0].capacity_nms;
    assert!(matches!(
        build(hardware, &[full, full, -full, -full]),
        Err(Error::NullBias(0))
    ));
    let coplanar = [wheels[0], wheels[1], wheels[0], wheels[1]];
    assert!(matches!(
        build(
            orbital_attitude_vehicle::Vehicle {
                wheels: &coplanar,
                ..hardware
            },
            &initial
        ),
        Err(Error::Hardware(
            orbital_attitude_vehicle::Error::TrackingAxes
        ))
    ));
    let vehicle = build(hardware, &initial)?;
    let pose = |angle: f64, epoch_s| {
        let half = angle.to_radians() / 2.;
        Endpoint {
            attitude: Q::checked(Quaternion([half.cos(), 0., 0., half.sin()])).unwrap(),
            epoch_s,
            rate_inertial_deg_s: V::ZERO,
        }
    };
    let start = pose(-45., 0.);
    let end = pose(45., 150.);
    let x = V([1., 0., 0.]);
    // Add a multiple of [1,1,-1,-1]. The inertial total stays fixed.
    let compare = |h: &[f64]| -> Result<_, Error> {
        let t = direct(&build(hardware, h)?, start, end, Hold::Terminal)?;
        let Evidence::Stored(_, _, margins) = t.direct_evidence else {
            unreachable!()
        };
        let total = t.momentum.unwrap().total_inertial_nms;
        println!(
            "Initial {h:?}, inertial H {total:?}, first wheel margin {} N m s",
            margins[0].0
        );
        Ok((total.0.map(f64::to_bits), margins[0].0))
    };
    let a = compare(&[0.03125, -0.03125, 0., 0.])?;
    let b = compare(&[0.0625, 0., -0.03125, -0.03125])?;
    assert_eq!(a.0, b.0);
    assert_ne!(a.1, b.1);
    let plan = plan(
        &vehicle,
        start,
        end,
        Hold::Terminal,
        &[Cone::new("sensor", x, Some(x), 10., 180.)?],
    )?;
    assert_eq!(plan.search.unwrap().tried, 40);
    let t = plan.transition;
    track(&t, hardware, allocation, &initial, start.attitude)?;
    let momentum = t.momentum.as_ref().unwrap();
    let model = sim::Model {
        vehicle: hardware,
        allocation,
        plates: &[],
        bias_nm: V::ZERO,
        gravity_gradient: false,
        drag: false,
        srp: false,
        mu_km3_s2: 398600.4418,
        radius_km: 6378.1363,
    };
    let dt = 1. / 128.;
    let references = (0..=(end.epoch_s / dt) as usize)
        .map(|i| {
            let r = t.reference_at(i as f64 * dt)?;
            let mut row = [0.; 10];
            row[..4].copy_from_slice(&r.attitude.0);
            row[4..7].copy_from_slice(&r.rate_inertial_rad_s.vector().0);
            row[7..].copy_from_slice(&r.acceleration_inertial_rad_s2.vector().0);
            Ok(row)
        })
        .collect::<Result<Vec<_>, Error>>()?;
    let run = sim::Run {
        epoch_s: 0.,
        duration_s: end.epoch_s,
        step_s: dt,
        initial: sim::Initial {
            attitude: start.attitude.quaternion(),
            body_rate_rad_s: V::ZERO,
            wheel_momentum_nms: &initial,
        },
        mode: sim::Mode::IdealTracking {
            tick_s: dt,
            gains: sim::Gains {
                omega_n: 3.,
                zeta: 1.,
            },
            references: sim::Rows::Typed(&references),
            settle_s: 0.,
        },
        orbit: None,
        solver: sim::Solver::default(),
        diagnostics: true,
    };
    let sum = |values: &[f64]| {
        axes.iter()
            .zip(values)
            .fold(V::ZERO, |v, (a, &u)| v + a.scale(u))
    };
    let total = start.attitude.rotate(sum(&initial));
    let null = |h: &[f64]| h[0] + h[1] - h[2] - h[3];
    let max = |v: V| v.0.into_iter().map(f64::abs).fold(0., f64::max);
    assert!(max(total - momentum.total_inertial_nms) < 1e-14);
    let mut next = initial;
    let mut last = [0.; 4];
    let mut peak = [0_f64; 4];
    let mut drift = 0_f64;
    let mut tracking = 0_f64;
    let mut samples = 0;
    let outcome = run
        .prepare(&model)
        .unwrap()
        .simulate(|node, d| {
            let d = d.unwrap();
            let h = d.wheel_momentum_nms;
            let u = d.applied_wheel_nm;
            let jw = V(hardware.inertia_kg_m2.map(|r| V(r).dot(d.body_rate_rad_s)));
            let actual = Q::checked(node.attitude).unwrap().rotate(jw + sum(h));
            drift = drift.max(max(actual - total));
            tracking = tracking.max(d.tracking_error_deg);
            assert!(max(d.reaction_nm + sum(u)) < 1e-14);
            assert!((null(h) - null(&initial)).abs() < 1e-11);
            for i in 0..4 {
                assert!((h[i] - next[i]).abs() < 1e-12);
                assert!(h[i].abs() <= wheels[i].capacity_nms && u[i].abs() <= wheels[i].rated_nm);
                peak[i] = peak[i].max(u[i].abs());
                next[i] = h[i] + u[i] * dt;
            }
            if node.epoch_s == end.epoch_s {
                assert_eq!(u, last);
            } else {
                last.copy_from_slice(u);
            }
            samples += 1;
            Ok(())
        })
        .unwrap();
    assert_eq!(samples, references.len());
    assert!(
        peak.iter()
            .zip(wheels)
            .all(|(&p, w)| p > 1e-3 && p <= w.rated_nm * (1. - torque_headroom))
    );
    let error = outcome
        .wheel_momentum_nms
        .iter()
        .zip(momentum.final_wheels_nms.as_slice())
        .map(|(a, b)| (a - b).abs())
        .fold(0., f64::max);
    println!(
        "Pyramid peaks {peak:?} N m, H drift {drift:e} N m s, tracking {tracking:e} deg, final wheel error {error:e} N m s"
    );
    assert!(drift < 1e-9 && tracking < 0.05 && error < 1e-8);
    Ok(())
}
