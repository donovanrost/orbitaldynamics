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
            track(t, hardware, start.attitude)?;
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
    Ok(())
}

// A fixed estimate at the departure pose, independent of the sampled command.
fn track(
    t: &Transition,
    vehicle: orbital_attitude_vehicle::Vehicle,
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
    let rows = std::array::from_fn::<_, 3, _>(|i| vehicle.wheels[i].axis_body);
    let config = Config::new(
        Spec {
            vehicle,
            allocation: Allocation { rows_body: &rows },
            period_s: 1.,
            gains: Some(Gains {
                omega_n: 0.2,
                zeta: 1.,
            }),
        },
        Capacity {
            wheels: 3,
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
        requested_nm: &mut [0.; 3],
        limited_nm: &mut [0.; 3],
        clips: &mut [Clips::default(); 3],
        trace: None,
    };
    prepare(
        &config,
        &estimate,
        Demand::Track(&reference),
        &[0.; 3],
        Interval {
            elapsed_s: 0.,
            hold_s: 1.,
        },
        held,
    )
    .unwrap()
    .evaluate(&mut [Staged::default(); 3])
    .unwrap();
    assert_ne!(command, V::ZERO);
    Ok(())
}
