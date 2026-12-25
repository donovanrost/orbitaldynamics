use super::*;

// Independent, unblocked evaluation in the original quadrature order.
fn scalar(sphere: Sphere, nodes: &Nodes, flux: &mut Vec<f64>) -> (f64, usize) {
    let Sphere {
        r,
        linear_v,
        inv,
        beta,
        conditional,
        radius,
    } = sphere;
    let mut peak: f64 = 0.;
    let mut rate = 0.;
    flux.clear();

    let quad = |a: M| {
        let (xx, yy, zz) = (a[(0, 0)], a[(1, 1)], a[(2, 2)]);
        let (xy, yz, xz) = (
            a[(0, 1)] + a[(1, 0)],
            a[(1, 2)] + a[(2, 1)],
            a[(0, 2)] + a[(2, 0)],
        );
        move |x: f64, y: f64, z: f64| {
            x * (xx * x + xy * y + xz * z) + y * (yy * y + yz * z) + zz * z * z
        }
    };

    let radial = quad(beta * radius);
    let variance = quad(conditional);
    // The Frobenius norm bounds the standard deviation squared in every
    // direction. Far from the grazing band only one antipode contributes.
    let band = 38. * conditional.norm().sqrt() + radius * beta.norm();
    flux.reserve(nodes.x.len());
    for i in 0..nodes.x.len() {
        let (x, y, z) = (nodes.x[i], nodes.y[i], nodes.z[i]);
        let n = V::new(x, y, z);
        let speed = radial(x, y, z);
        let projection = n.dot(&linear_v);
        if projection.abs() > band {
            let d = (-radius.copysign(projection)) * n - r;
            let f = (projection.abs() - speed) * (-0.5 * d.dot(&(inv * d))).exp();
            peak = peak.max(f);
            flux.push(f);
            rate += nodes.weight[i] * f;
            continue;
        }
        let sigma = variance(x, y, z).max(0.).sqrt();
        for (mean, sign) in [(speed + projection, radius), (speed - projection, -radius)] {
            let inward = if mean <= -8. * sigma {
                -mean
            } else if mean >= 38. * sigma {
                continue;
            } else {
                let z = mean / sigma;
                sigma * 0.3989422804014327 * (-0.5 * z * z).exp()
                    - 0.5 * mean * libm::erfc(z * std::f64::consts::FRAC_1_SQRT_2)
            };
            // Keep the displacement intact in the density quadratic. Expanding
            // it loses digits for highly elongated position covariances.
            let d = sign * n - r;
            let f = inward.max(0.) * (-0.5 * d.dot(&(inv * d))).exp();
            peak = peak.max(f);
            flux.push(f);
            rate += nodes.weight[i] * f;
        }
    }

    (rate, flux.iter().filter(|&&f| f > peak * 1e-3).count())
}

fn compare(sphere: Sphere, nodes: &Nodes, scratch: &mut Vec<f64>) {
    let mut expected = Vec::new();
    let (rate, count) = scalar(sphere, nodes, &mut expected);
    let (actual, active) = sphere.sum(nodes, scratch);
    assert_eq!(rate.to_bits(), actual.to_bits());
    assert_eq!(count, active);
    assert_eq!(expected.len(), scratch.len());
    for (a, b) in expected.iter().zip(scratch) {
        assert_eq!(a.to_bits(), b.to_bits());
    }
}

#[test]
fn workbook_sample() {
    // A propagated workbook sample with an elongated position covariance.
    let r = V::from([4.562767073893156, -11.534919607797747, 4.043738071850839]);
    let v = V::from([-1.0718416859797921, -0.6126999294761779, 1.8495804270839056]);
    let beta = M::from_column_slice(&[
        0.0003734210507619906,
        -0.0005398454447407275,
        0.0003624700594864194,
        -0.0007262389391424762,
        -0.0010115469880291883,
        -0.00038356158204511104,
        -3.077395447981246e-05,
        -0.0006596474415880849,
        8.203645969739881e-05,
    ]);
    let sphere = Sphere {
        r,
        linear_v: v - beta * r,
        inv: M::from_column_slice(&[
            1274.8252430656903,
            866.0936370124483,
            1057.0288474799804,
            866.0936370124485,
            588.4390948999009,
            718.2637123746434,
            1057.0288474799804,
            718.2637123746433,
            877.4799011797002,
        ]),
        beta,
        conditional: M::from_column_slice(&[
            1.4688713525395133e-10,
            5.332630710841663e-11,
            -8.19915385382613e-11,
            5.3326499533973455e-11,
            3.271450592926472e-11,
            -9.304541674897554e-12,
            -8.199113061397017e-11,
            -9.304396307103146e-12,
            1.5875108522802337e-10,
        ]),
        radius: 0.01,
    };
    compare(sphere, rule(5810), &mut Vec::new());
}

#[test]
fn grazing_underflow_and_zero_flux() {
    let mut scratch = Vec::new();
    let mut sphere = Sphere {
        r: V::zeros(),
        linear_v: V::zeros(),
        inv: M::identity(),
        beta: M::zeros(),
        conditional: M::zeros(),
        radius: 0.01,
    };
    let nodes = rule(5810);
    compare(sphere, nodes, &mut scratch);
    assert!(scratch.iter().all(|&f| f == 0.));
    sphere.conditional = M::identity();
    sphere.linear_v = V::new(-8., 38., -0.);
    compare(sphere, nodes, &mut scratch);
    sphere.r = V::new(39., 0., 0.);
    compare(sphere, nodes, &mut scratch);
    assert!(scratch.iter().all(|&f| f == 0.));
}

#[test]
fn random_spheres_match_each_flux_in_order() {
    let mut seed = 17_u64;
    let mut draw = || {
        seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
        (seed >> 11) as f64 / (1_u64 << 52) as f64 - 1.
    };
    let mut scratch = Vec::new();
    for i in 0..96 {
        let a = M::from_fn(|_, _| draw());
        let b = M::from_fn(|_, _| draw());
        let sphere = Sphere {
            r: V::from_fn(|_, _| draw()),
            linear_v: V::from_fn(|_, _| draw()),
            inv: a * a.transpose() * 10f64.powi(i % 5),
            beta: M::from_fn(|_, _| draw()),
            conditional: b * b.transpose() * 10f64.powi(-(i % 12)),
            radius: 0.01,
        };
        compare(
            sphere,
            rule([1202, 2702, 5810][i as usize % 3]),
            &mut scratch,
        );
    }
}
