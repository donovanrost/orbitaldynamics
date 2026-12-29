use orbital_data_storage_recorder::{Flow, Interval, balance, bits, megabytes};
use orbital_foundation_rotation::{Quaternion, UnitQuaternion, Vector3};
use orbital_j2::State;
use orbital_link_pass::*;
use orbital_orientation::era;

const R: f64 = 6378.137;
const MU: f64 = 398600.4418;

fn unit(v: Vector3) -> Vector3 {
    v.scale(1. / v.dot(v).sqrt())
}

// In this equatorial scenario the reference north axis is perpendicular to
// both boresights. Roll is the active parent-to-antenna rotation around +Z.
fn mount(z: Vector3, roll: f64) -> Triad {
    let x = unit(Vector3([0., 0., 1.]).cross(z));
    let y = z.cross(x);
    let (s, c) = (roll / 2.).sin_cos();
    let q = UnitQuaternion::checked(Quaternion([c, 0., 0., s])).unwrap();
    Triad(
        Triad::from_rotation(q)
            .0
            .map(|Vector3([a, b, d])| x.scale(a) + y.scale(b) + z.scale(d)),
    )
}

fn geometry(t: f64) -> Result<Geometry, &'static str> {
    // J2000 UT1, equatorial inertial axes. Initial longitude -0.30 rad.
    let (s, c) = (era(0., 0.) - 0.30).sin_cos();
    let radius = R + 500.;
    let speed = (MU / radius).sqrt();
    let mut state = State {
        t: 0.,
        r: [radius * c, radius * s, 0.],
        v: [-speed * s, speed * c, 0.],
    };
    if !state.advance(t, 5., MU, 1.5 * 1.08262668e-3 * MU * R * R) {
        return Err("invalid J2 state");
    }
    let spacecraft = Vector3(state.r);
    // Equator, longitude zero in Earth-fixed coordinates. Pure ERA rotation.
    let (s, c) = era(t, 0.).sin_cos();
    let up = Vector3([c, s, 0.]);
    let delta = up.scale(R) - spacecraft;
    let range_km = delta.dot(delta).sqrt();
    let los = delta.scale(1. / range_km);
    let elevation_deg = (-los.dot(up)).clamp(-1., 1.).asin().to_degrees();
    Ok(Geometry {
        range_km,
        elevation_deg,
        pointing: Some(Pointing {
            los,
            spacecraft: mount(unit(spacecraft).scale(-1.), 0.1),
            ground: mount(los.scale(-1.), 0.),
            relative_tilt_deg: None,
        }),
    })
}

fn main() {
    let radio = Radio {
        spacecraft: Terminal {
            pattern: Pattern::Gaussian {
                peak_dbi: 6.,
                width_deg: 80.,
                floor_dbi: -25.,
            },
            polarization: 1.,
        },
        ground: Terminal {
            pattern: Pattern::Gaussian {
                peak_dbi: 12.,
                width_deg: 30.,
                floor_dbi: -20.,
            },
            polarization: 1.,
        },
        frequency_hz: 2.2e9,
        transmit_power_w: 10.,
        line_loss_db: 1.,
        system_temperature_k: 250.,
    };
    let clocks = Transmission {
        threshold: Threshold::EsN0(2.),
        implementation_loss_db: 0.,
        modulation_loss_db: 0.,
        required_margin_db: 1.,
        net_bits_per_symbol: 1.,
        roll_off: 0.25,
        allocated_bandwidth_hz: 5e6,
    }
    .prepare(&[2e5, 1e6, 4e6])
    .unwrap();
    let controls = Controls {
        max_step_s: 10.,
        time_tolerance_s: 0.001,
    };
    let policy = Policy {
        minimum_elevation_deg: 5.,
        acquisition_s: 2.,
    };
    let offers =
        [("early", 50., 280.), ("late", 280., 600.)].map(|(id, starts_at_s, ends_at_s)| {
            let p = solve(
                &radio,
                Contact {
                    starts_at_s,
                    ends_at_s,
                },
                controls,
                policy,
                &clocks,
                geometry,
            )
            .unwrap();
            assert_eq!(p.status, Status::Supported);
            println!(
                "{id}: {} potential bits, {:?} s at {} bit/s",
                p.supported_bits, p.segments, p.information_rate_bps
            );
            (id, p)
        });
    // Frozen J2 case. Both alternatives pay lock time and use the fast clock.
    for ((_, pass), seconds) in offers.iter().zip([86.587646484375, 106.8739013671875]) {
        assert_eq!(pass.symbol_rate_sps, 4e6);
        assert_eq!(pass.segments.len(), 1);
        assert_eq!(pass.supported_bits, seconds * 4e6);
    }
    let potential: f64 = offers.iter().map(|(_, p)| p.supported_bits).sum();
    // External allocation grants only the early contact. Inventory is smaller
    // than this offer. Link does not decide allocation or actual delivery.
    let (id, assigned) = &offers[0];
    let inventory = bits(1.);
    let mut fill = inventory;
    let mut delivered = 0.;
    let mut offered = 0.;
    for (start, stop, rate) in assigned.intervals() {
        let duration_s = stop - start;
        offered += duration_s * rate;
        let flow = Flow {
            generated: 0.,
            write_limit: 0.,
            offer: rate,
            tx_cap: rate,
            read_limit: rate,
        };
        let step = balance(fill, bits(64.), Interval { flow, duration_s }).unwrap();
        fill = step.fill;
        delivered += step.delivered;
    }
    assert_eq!(offered, assigned.supported_bits);
    assert!(potential > offered && offered > delivered);
    assert_eq!(delivered, offered.min(inventory));
    assert_eq!(fill + delivered, inventory);
    assert_eq!(megabytes(delivered), megabytes(offered).min(1.));
    assert_eq!(
        (delivered, megabytes(delivered), fill),
        (8_000_000., 1., 0.)
    );
    println!(
        "orbiter / equator / {id}: {} MB potential, {} MB assigned, {} MB delivered",
        megabytes(potential),
        megabytes(offered),
        megabytes(delivered)
    );
}
