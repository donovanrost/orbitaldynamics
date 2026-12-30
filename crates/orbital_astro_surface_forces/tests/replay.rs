//! Replay captured Elixir stages, including the two sides of each eclipse
//! boundary. The development capture can also supply an exhaustive local trace.
mod common;
use common::*;
use orbital_astro_surface_forces::{drag::ExponentialDrag, pressure::CannonballPressure};
use orbital_trajectory::{force_shadow::Disks, DiskRadii};

fn replay(text: &str, exact: bool) {
    let drag = ExponentialDrag::new(DRAG).unwrap();
    let light = CannonballPressure::new(PRESSURE).unwrap();
    let mut regimes = [false; 3];
    for (i, line) in text
        .lines()
        .filter(|line| !line.starts_with('#'))
        .enumerate()
    {
        let x = numbers(line);
        let r = x[1..4].try_into().unwrap();
        let v = x[4..7].try_into().unwrap();
        let sun = x[7..10].try_into().unwrap();
        let t = drag.terms(r, v).unwrap();
        let p = drag.partials(r, v).unwrap();
        let q = light.partials(r, sun).unwrap();
        let nu = light.lighting(r, sun).unwrap();
        let (_, g) = Disks::new(
            r,
            sun,
            DiskRadii {
                source_km: PRESSURE.sun_radius_km,
                occulter_km: EARTH,
            },
        )
        .unwrap()
        .lighting_gradient()
        .unwrap();
        let m = light.switching_margins(r, sun).unwrap();
        let regime = |n: f64| {
            if n == 0. {
                0
            } else if n == 1. {
                2
            } else {
                1
            }
        };
        assert_eq!(regime(nu), regime(x[42]));
        regimes[regime(nu)] = true;
        for j in 0..3 {
            assert_eq!(m[j].signum(), x[46 + j].signum())
        }
        let mut values = vec![t.altitude_km, t.density_kg_m3];
        values.extend(t.air_km_s);
        values.extend(t.relative_km_s);
        values.extend(t.acceleration_km_s2);
        values.extend(p.d_position.into_iter().flatten());
        values.extend(p.d_velocity.into_iter().flatten());
        values.extend(p.d_cd);
        values.push(nu);
        values.extend(g);
        values.extend(m);
        values.extend(light.acceleration(r, sun).unwrap());
        values.extend(q.acceleration);
        values.extend(q.d_position.into_iter().flatten());
        values.extend(q.d_cr);
        assert_eq!(values.len() + 10, x.len());
        for (j, a) in values.into_iter().enumerate() {
            let col = j + 10;
            let b = x[col];
            let abs = match col {
                42..=48 => 2e-13, // fraction, gradient / km and dimensionless margins
                49.. => 2e-23,    // pressure and derivatives in km and seconds
                _ => 0.,
            };
            if exact {
                assert_eq!(a.to_bits(), b.to_bits(), "row {i} col {col}: {a} vs {b}")
            } else {
                assert!(
                    (a - b).abs() <= abs + 2e-13 * b.abs(),
                    "row {i} col {col}: {a} vs {b}"
                )
            }
        }
    }
    assert!(regimes.into_iter().all(|seen| seen));
}

#[test]
fn reference_stages() {
    replay(include_str!("stages.csv"), false);
}

#[test]
#[ignore = "requires same-host scalar capture, see docs/rust.md"]
fn full_trace() {
    let path = std::env::var("SURFACE_TRACE").unwrap();
    for suffix in ["0", "820497600", "grid"] {
        replay(
            &std::fs::read_to_string(format!("{path}.{suffix}")).unwrap(),
            true,
        )
    }
}
