use std::f64::consts::PI;

/// Fraction of the projected site ellipse inside the circular solar image.
/// Bias is along x. Integrate the smaller chord between successive crossings.
pub fn fraction(a: f64, b: f64, r: f64, d: f64) -> f64 {
    if a <= 0. || b <= 0. || d >= a + r {
        return 0.;
    }
    if d + a.max(b) <= r {
        return 1.;
    }
    if d + r <= a.min(b) {
        return r * r / (a * b);
    }
    let lo = (-a).max(d - r);
    let hi = a.min(d + r);
    let k = 1. - (b / a).powi(2);
    let c = b * b + (d - r) * (d + r);
    let disc = d * d - k * c;
    let mut points = [lo, hi, hi, hi];
    if disc >= 0. {
        let q = d + disc.sqrt();
        if q > 0. {
            points[1] = (c / q).clamp(lo, hi);
        }
        if k != 0. {
            points[2] = (q / k).clamp(lo, hi);
        }
    }
    points.sort_unstable_by(f64::total_cmp);
    let primitive = |x: f64| {
        let t = x.clamp(-1., 1.);
        t.asin() + t * ((1. - t) * (1. + t)).sqrt()
    };
    let mut area = 0.;
    for pair in points.windows(2) {
        let (u, v) = (pair[0], pair[1]);
        if u == v {
            continue;
        }
        let x = (u + v) * 0.5;
        area += if (k * x - 2. * d) * x + c <= 0. {
            a * b * (primitive(v / a) - primitive(u / a))
        } else {
            r * r * (primitive((v - d) / r) - primitive((u - d) / r))
        };
    }
    (area / (PI * a * b)).clamp(0., 1.)
}

#[test]
fn containment_tangency_and_equal_circle_lens() {
    assert_eq!(fraction(2., 1., 1., 3.), 0.);
    assert_eq!(fraction(2., 1., 1., 4.), 0.);
    assert_eq!(fraction(2., 1., 3., 1.), 1.);
    assert_eq!(fraction(2., 1., 0.5, 0.), 0.125);
    for d in [0.1_f64, 1., 1.9, 2.0_f64.next_down()] {
        let lens = 2. * (d / 2.).acos() - (d / 2.) * (4. - d * d).sqrt();
        assert!((fraction(1., 1., 1., d) - lens / PI).abs() < 1e-12);
    }
}
