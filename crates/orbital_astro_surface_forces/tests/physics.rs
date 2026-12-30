mod common;
use common::*;
use orbital_astro_surface_forces::{drag::*, pressure::*};
use orbital_trajectory::{dot, V};
use std::array::from_fn;

fn norm(x: V) -> f64 {
    dot(x, x).sqrt()
}
fn difference(a: V, b: V) -> V {
    from_fn(|i| a[i] - b[i])
}
fn close(a: f64, b: f64, tolerance: f64) {
    assert!((a - b).abs() <= tolerance * b.abs(), "{a} != {b}")
}
fn check_columns(x: V, steps: V, matrix: [V; 3], evaluate: impl Fn(V) -> V) {
    for (j, h) in steps.into_iter().enumerate() {
        let mut plus = x;
        let mut minus = x;
        plus[j] += h;
        minus[j] -= h;
        let measured = difference(evaluate(plus), evaluate(minus)).map(|a| a / (2. * h));
        let expected = from_fn(|i| matrix[i][j]);
        assert!(
            norm(difference(measured, expected)) <= 1e-6 * norm(expected),
            "{measured:?} != {expected:?}"
        );
    }
}

#[test]
fn independent_si_drag_and_derivatives() {
    let drag = ExponentialDrag::new(DRAG).unwrap();
    for row in include_str!("drag.csv").lines() {
        let data = numbers(row);
        let r = data[..3].try_into().unwrap();
        let v = data[3..6].try_into().unwrap();
        let t = drag.terms(r, v).unwrap();
        let p = drag.partials(r, v).unwrap();
        let slope = drag.density_slope(t.density_kg_m3).unwrap();
        let mut values = vec![t.density_kg_m3, slope];
        values.extend(p.acceleration);
        for m in [p.d_position, p.d_velocity] {
            for j in 0..3 {
                values.extend(m.map(|row| row[j]))
            }
        }
        values.extend(p.d_cd);
        assert_eq!(values.len(), data.len() - 6);
        for (x, y) in values.into_iter().zip(&data[6..]) {
            close(x, *y, 2e-13)
        }
        assert!(dot(p.acceleration, t.relative_km_s) < 0.);
        let h = t.altitude_km;
        close(
            (drag.density(h + 0.001).unwrap() - drag.density(h - 0.001).unwrap()) / 0.002,
            slope,
            1e-6,
        );
        check_columns(r, [0.001; 3], p.d_position, |x| {
            drag.acceleration(x, v).unwrap()
        });
        check_columns(v, [0.0001; 3], p.d_velocity, |x| {
            drag.acceleration(r, x).unwrap()
        });
    }
}

#[test]
fn corotation_scaling_and_limits() {
    let drag = ExponentialDrag::new(DRAG).unwrap();
    let r = [7000., 0., 0.];
    let v = [0., 7.55, 0.];
    let a = drag.acceleration(r, v).unwrap();
    assert!(a[1] < 0. && a[0] == 0. && a[2] == 0.);
    let zero = drag
        .partials(r, [0., 7000. * DRAG.rotation_rad_s, 0.])
        .unwrap();
    assert_eq!(zero.acceleration, [0.; 3]);
    assert_eq!(zero.d_velocity, [[0.; 3]; 3]);
    assert_eq!(zero.d_position, [[0.; 3]; 3]);
    assert_eq!(zero.d_cd, [0.; 3]);
    let mut p = DRAG;
    p.atmosphere.reference_density_kg_m3 *= 2.;
    for input in [
        p,
        DragInputs {
            area_m2: 4.,
            ..DRAG
        },
        DragInputs { cd: 4.4, ..DRAG },
        DragInputs {
            mass_kg: 125.,
            ..DRAG
        },
    ] {
        assert_eq!(
            ExponentialDrag::new(input)
                .unwrap()
                .acceleration(r, v)
                .unwrap(),
            a.map(|x| 2. * x)
        )
    }
    p.atmosphere.reference_density_kg_m3 = 0.;
    assert_eq!(
        ExponentialDrag::new(p).unwrap().acceleration(r, v),
        Ok([0.; 3])
    );
    assert_eq!(drag.terms([EARTH, 0., 0.], v).unwrap().altitude_km, 0.);
    assert_eq!(
        drag.acceleration([EARTH.next_down(), 0., 0.], v),
        Err(DragError::NegativeAltitude)
    );
    assert_eq!(
        drag.acceleration(r, [f64::NAN; 3]),
        Err(DragError::NonFinite)
    );
    p.atmosphere.reference_altitude_km = 1e6;
    assert_eq!(
        ExponentialDrag::new(p).unwrap().acceleration(r, v),
        Err(DragError::DensityArithmetic)
    );
    p.atmosphere.scale_height_km = 0.;
    for bad in [
        p,
        DragInputs {
            mass_kg: 0.,
            ..DRAG
        },
        DragInputs { cd: -1., ..DRAG },
        DragInputs {
            area_m2: -1.,
            ..DRAG
        },
        DragInputs {
            rotation_rad_s: f64::NAN,
            ..DRAG
        },
    ] {
        assert_eq!(
            ExponentialDrag::new(bad).unwrap_err(),
            DragError::InvalidConfiguration
        );
    }
}

#[test]
fn orekit_shared_sun() {
    let p = CannonballPressure::new(PressureInputs {
        mass_kg: 100.,
        area_m2: 10.,
        ..PRESSURE
    })
    .unwrap();
    let rows=include_str!("../../../packages/orbital_evidence/priv/validation/external_truth/orekit_13_1_7_srp/spots.csv");
    for (i, tol) in [5e-15, 0., 4e-11].into_iter().enumerate() {
        let row = numbers(rows.lines().nth(i).unwrap());
        assert_eq!(row[0], i as f64);
        let r = row[2..5].try_into().unwrap();
        let sun = row[8..11].try_into().unwrap();
        let expected = row[5..8].try_into().unwrap();
        let full =
            PRESSURE.pressure_pa * 1.3 * 0.1 / 1000. * (AU / norm(difference(r, sun))).powi(2);
        assert!(norm(difference(p.acceleration(r, sun).unwrap(), expected)) <= tol * full);
    }
}

#[test]
fn pressure_sign_scaling_and_refusals() {
    let law = CannonballPressure::new(PRESSURE).unwrap();
    let r = [7000., 0., 0.];
    let sun = [AU + 7000., 0., 0.];
    let a = law.acceleration(r, sun).unwrap();
    assert!(dot(a, difference(sun, r)) < 0.);
    close(a[0], -PRESSURE.pressure_pa * 1.3 * 2. / 250. / 1000., 1e-15);
    assert_eq!(
        law.acceleration(r, [2. * AU + 7000., 0., 0.]).unwrap(),
        a.map(|x| x / 4.)
    );
    for input in [
        PressureInputs {
            pressure_pa: 2. * PRESSURE.pressure_pa,
            ..PRESSURE
        },
        PressureInputs {
            area_m2: 4.,
            ..PRESSURE
        },
        PressureInputs {
            mass_kg: 125.,
            ..PRESSURE
        },
        PressureInputs {
            cr: 2.6,
            ..PRESSURE
        },
    ] {
        assert_eq!(
            CannonballPressure::new(input)
                .unwrap()
                .acceleration(r, sun)
                .unwrap(),
            a.map(|x| 2. * x)
        );
    }
    let zero = CannonballPressure::new(PressureInputs { cr: 0., ..PRESSURE })
        .unwrap()
        .partials(r, sun)
        .unwrap();
    assert_eq!(zero.acceleration, [0.; 3]);
    assert_eq!(zero.d_position, [[0.; 3]; 3]);
    close(zero.d_cr[0], a[0] / 1.3, 1e-15);
    for bad in [
        PressureInputs {
            area_m2: -1.,
            ..PRESSURE
        },
        PressureInputs {
            mass_kg: 0.,
            ..PRESSURE
        },
        PressureInputs {
            cr: 1.1e15,
            ..PRESSURE
        },
        PressureInputs {
            pressure_pa: 0.,
            ..PRESSURE
        },
        PressureInputs {
            au_km: f64::NAN,
            ..PRESSURE
        },
        PressureInputs {
            earth_radius_km: 0.,
            ..PRESSURE
        },
    ] {
        assert_eq!(
            CannonballPressure::new(bad).unwrap_err(),
            PressureError::InvalidConfiguration
        )
    }
    assert_eq!(law.acceleration(r, r), Err(PressureError::InsideBody));
    assert_eq!(
        law.acceleration([0.; 3], sun),
        Err(PressureError::InsideBody)
    );
    assert_eq!(law.acceleration(r, [0.; 3]), Err(PressureError::InsideBody));
    assert_eq!(
        law.acceleration(r, [f64::NAN; 3]),
        Err(PressureError::NonFinite)
    );
    assert_eq!(
        law.lighting([AU / 2., 0., 0.], [AU, 0., 0.]),
        Err(PressureError::DepthUnresolved)
    );
}

// Integrate vertical strips of the normalized solar disk. Independent of the
// factored lens and segment series, even for very thin crescents.
fn quadrature(r: V, sun: V) -> f64 {
    let s = difference(sun, r);
    let a = (PRESSURE.sun_radius_km / norm(s)).asin();
    let b = (EARTH / norm(r)).asin() / a;
    let d = (-dot(s, r) / (norm(s) * norm(r))).acos() / a;
    let n = 40000;
    let width = 2. / n as f64;
    let covered = (0..n)
        .map(|i| {
            let x = (i as f64 + 0.5) * width - 1.;
            (1. - x * x).min(b * b - (x - d) * (x - d)).max(0.).sqrt()
        })
        .sum::<f64>();
    1. - 2. * width * covered / std::f64::consts::PI
}

#[test]
fn penumbra_area_and_gradient() {
    let law = CannonballPressure::new(PRESSURE).unwrap();
    let sun = [AU, 0., 0.];
    let mut last = 0.;
    for y in [6300., 6355., 6378., 6400., 6450.] {
        let r = [-7000., y, 0.];
        let nu = law.lighting(r, sun).unwrap();
        assert!(nu >= last && (nu - quadrature(r, sun)).abs() < 2e-6);
        last = nu;
        let p = law.partials(r, sun).unwrap();
        // Along the Sun axis the change is tiny compared with the transverse
        // eclipse gradient. Use a longer baseline to resolve that column.
        let steps = if nu == 1. {
            [1.; 3]
        } else {
            [0.5, 0.005, 0.005]
        };
        check_columns(r, steps, p.d_position, |x| {
            law.acceleration(x, sun).unwrap()
        });
        if y == 6300. {
            assert_eq!(nu, 0.);
            assert_eq!(p.d_position, [[0.; 3]; 3]);
        }
    }
    assert_eq!(last, 1.);
}
