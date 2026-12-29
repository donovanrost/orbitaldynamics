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
