use orbital_attitude_slew::*;
use std::f64::consts::FRAC_1_SQRT_2 as H;

fn main() -> Result<(), Error> {
    let caps = Caps {
        rate: 4.,
        accel: 1.,
    };
    let wheels = Triad {
        inertia_kg_m2: [V([2., 0., 0.]), V([0., 3., 0.]), V([0., 0., 4.])],
        capacity_nms: V([0.2; 3]),
        motor_nm: V([0.1; 3]),
        momentum_headroom: 0.1,
        torque_headroom: 0.2,
        total_inertial_nms: V::ZERO,
    };
    let vehicle = Vehicle::new(caps, 1., Some(wheels))?;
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
            track(t, wheels, start.attitude)?;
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
        let full = Vehicle::new(
            caps,
            1.,
            Some(Triad {
                total_inertial_nms: V([0., 0., 0.19]),
                ..wheels
            }),
        )?;
        assert!(matches!(
            plan(&full, start, end, Hold::BeforeSlew, &cones),
            Err(Error::Capacity)
        ));
    }
    Ok(())
}

// A fixed estimate at the departure pose, independent of the sampled command.
fn track(t: &Transition, triad: Triad, departure: Q) -> Result<(), Error> {
    use orbital_attitude_control::*;
    let phase = t
        .phases
        .iter()
        .find(|p| p.kind == Kind::Accelerate)
        .unwrap();
    let reference = t.reference_at(t.origin_s + (phase.start_s + phase.end_s) / 2.)?;
    assert_ne!(reference.rate_inertial_rad_s.vector(), V::ZERO);
    assert_ne!(reference.acceleration_inertial_rad_s2.vector(), V::ZERO);
    let wheels = std::array::from_fn::<_, 3, _>(|i| {
        let mut axis = V::ZERO;
        axis.0[i] = 1.;
        Wheel {
            axis,
            allocation: axis,
            capacity_nms: triad.capacity_nms.0[i],
            rated_nm: triad.motor_nm.0[i],
            rotor_kg_m2: 0.,
            curve: &[],
        }
    });
    let config = Config::new(
        Spec {
            inertia_kg_m2: triad.inertia_kg_m2.map(|v| v.0),
            wheels: &wheels,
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
