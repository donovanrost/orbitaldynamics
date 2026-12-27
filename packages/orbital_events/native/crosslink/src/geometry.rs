pub type V = [f64; 3];
pub fn dot(a: V, b: V) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
pub fn add(a: V, b: V) -> V {
    std::array::from_fn(|i| a[i] + b[i])
}
pub fn sub(a: V, b: V) -> V {
    std::array::from_fn(|i| a[i] - b[i])
}
pub fn mul(a: V, k: f64) -> V {
    a.map(|x| x * k)
}
pub fn cross([x, y, z]: V, [u, v, w]: V) -> V {
    [y * w - z * v, z * u - x * w, x * v - y * u]
}
pub fn norm(a: V) -> f64 {
    dot(a, a).sqrt()
}
pub fn unit(a: V) -> V {
    mul(a, 1. / norm(a))
}
pub fn angle(a: V, b: V) -> f64 {
    norm(cross(a, b)).atan2(dot(a, b))
}
pub type Q = (f64, f64, f64, f64);
pub fn rotate((w, x, y, z): Q, v: V) -> V {
    let u = [x, y, z];
    let t = mul(cross(u, v), 2.);
    add(v, add(mul(t, w), cross(u, t)))
}

// Exterior ellipse normal. In the meridian plane solve for the normal angle
// by rotating the residual onto its tangent. Its derivative is -(M + h).
fn ellipse(x: f64, y: f64, a: f64, e2: f64) -> (f64, f64) {
    let mut s = y / (x * x + y * y).sqrt();
    let mut c = x / (x * x + y * y).sqrt();
    for _ in 0..6 {
        let k = 1. - e2 * s * s;
        let n = a / k.sqrt();
        let h = x * c + y * s - n * k;
        let delta = (y * c - x * s + n * e2 * s * c) / (h + n * (1. - e2) / k);
        if delta.abs() < 2e-15 {
            return (h, s * n);
        }
        let l = (1. + delta * delta).sqrt();
        (s, c) = ((s + c * delta) / l, (c - s * delta) / l);
    }
    let n = a / (1. - e2 * s * s).sqrt();
    (x * c + y * s - n * (1. - e2 * s * s), s * n)
}

pub fn clearance(r: V, b: V, u: V, length: f64, p: V, a: f64, polar: f64) -> Option<f64> {
    let e2 = 1. - (polar / a).powi(2);
    let k = e2 / (1. - e2);
    let (z, w, v) = (dot(r, p), dot(b, p), dot(u, p));
    if dot(r, r) + k * z * z <= a * a || dot(b, b) + k * w * w <= a * a {
        return None;
    }
    // The scaled segment gives an exact intersection test and a continuous
    // negative sign proxy even through the centre (undefined geodetic normal).
    let t = (-(dot(r, u) + k * z * v) / (1. + k * v * v)).clamp(0., length);
    let q = add(r, mul(u, t));
    let d2 = dot(q, q) + k * dot(q, p).powi(2);
    if d2 <= a * a || e2 == 0. {
        return Some(d2.sqrt() - a);
    }
    let along = dot(r, u);
    // A line intersecting the body beyond the segment can project to
    // the ellipse centre. The segment minimum is then the near endpoint.
    if along > a * e2 / (1. - e2).sqrt() || along + length < -a * e2 / (1. - e2).sqrt() {
        let (end, y) = if along > 0. { (r, z) } else { (b, w) };
        return Some(ellipse(norm(cross(end, p)), y, a, e2).0);
    }
    let perp = sub(p, mul(u, v));
    let l = norm(perp);
    let q = sub(r, mul(u, along));
    let y = if l > 1e-13 { dot(q, perp) / l } else { 0. };
    let (h, ns) = ellipse((dot(q, q) - y * y).max(0.).sqrt(), y, a, e2 * l * l);
    if h <= 0. {
        // The infinite line penetrates, but the finite segment missed.
        return Some(
            ellipse(norm(cross(r, p)), z, a, e2)
                .0
                .min(ellipse(norm(cross(b, p)), w, a, e2).0),
        );
    }
    // Lift the silhouette normal to the supporting point on the ellipsoid.
    let foot = -e2 * ns * l * v - along;
    if (0. ..=length).contains(&foot) {
        Some(h)
    } else {
        let (end, y) = if foot < 0. { (r, z) } else { (b, w) };
        Some(ellipse(norm(cross(end, p)), y, a, e2).0)
    }
}

// A limb point is R*(k*rhat + l*e), e a unit azimuth in the sky plane.
// Direct sunlight requires dot(point, sun) >= R^2. Clamp the look
// azimuth to the resulting arc, including its two cusps.
pub fn sunlight(r: V, look: V, sun: V, radius: f64, screen: Option<f64>) -> (f64, f64, f64) {
    let radial = unit(r);
    let k = radius / norm(r);
    let l = (1. - k * k).sqrt();
    let axial = dot(radial, sun);
    let side = sub(sun, mul(radial, axial));
    let m = norm(side);
    let cut = radius - k * axial;
    let illumination = (l * m - cut) / norm(sun);
    let z = dot(look, radial);
    let ray = sub(look, mul(radial, z));
    let h = norm(ray);
    let nearest_lit = m == 0. || h == 0. || l * dot(ray, side) >= cut * h;
    let best = if nearest_lit {
        h
    } else {
        let cos = (cut / (l * m)).clamp(-1., 1.);
        let x = dot(ray, side) / m;
        x * cos + dot(cross(ray, side), radial).abs() / m * (1. - cos * cos).sqrt()
    };
    let arc = (-l * z + k * best).clamp(-1., 1.).acos();
    if illumination <= 0. {
        return (arc, arc, illumination);
    }
    let disk = (-l * z + k * h).clamp(-1., 1.).acos();
    if z <= -l {
        // A ray through the disk can already be inside the lit region.
        let distance = norm(r) * (-z - (z * z - l * l).max(0.).sqrt());
        if dot(add(r, mul(look, distance)), sun) >= radius * radius {
            return (arc, 0., illumination);
        }
    } else if nearest_lit || screen.is_some_and(|limit| disk >= limit) {
        return (arc, arc, illumination);
    }
    let surface = terminator(r, look, sun, radius, arc);
    (arc, surface, illumination)
}

// Parameterize the terminator circle by x = cos(azimuth) measured from
// the observer's projection. Visibility clips x from below. Of the two
// azimuths at x, the one on the look ray's side always wins.
fn terminator(r: V, look: V, sun: V, radius: f64, arc: f64) -> f64 {
    let axis = unit(sun);
    let offset = radius * radius / norm(sun);
    let center = mul(axis, offset);
    let base = sub(center, r);
    let side = sub(r, mul(axis, dot(axis, r)));
    let radius_t = (radius * radius - offset * offset).sqrt();
    let e = 2. * radius_t * norm(side);
    if e == 0. {
        return arc;
    }
    let lo = (2. * (radius * radius - dot(center, r)) / e).max(-1.);
    if lo >= 1. {
        return arc;
    }
    let x_axis = unit(side);
    let a = dot(look, base);
    let b = radius_t * dot(look, x_axis);
    let c = radius_t * dot(look, cross(axis, x_axis)).abs();
    let d = dot(base, base) + radius_t * radius_t;
    // The apparent cosine is (a + b*x + c*sqrt(1-x²))/sqrt(d-e*x).
    // Its derivative has sign F. F' increases then decreases, turning
    // at e/(d+sqrt(d²-e²)). Split there and at zeros of F' so each
    // bracket contains at most one maximum, even on thin crescents.
    let value = |x: f64| (a + b * x + c * (1. - x * x).sqrt()) / (d - e * x).sqrt();
    let f = |x: f64| {
        (2. * b * d + e * a - b * e * x) * (1. - x * x).sqrt() + c * (e * (1. + x * x) - 2. * d * x)
    };
    let slope =
        |x: f64| -b * e * (1. - x * x) * (1. - x * x).sqrt() + c * (e * x * (3. - x * x) - 2. * d);
    let peak = (e / (d + (d * d - e * e).max(0.).sqrt())).max(lo);
    let mut best = arc.cos().max(value(1.));
    let mut check = |l: f64, h: f64| {
        if f(l) > 0. && f(h) <= 0. {
            best = best.max(value(bisect(l, h, |x| f(x) > 0.)));
        }
    };
    for (l, h) in [(lo, peak), (peak, 1.)] {
        if h <= l {
            continue;
        }
        let positive = slope(l) > 0.;
        if positive != (slope(h) > 0.) {
            let split = bisect(l, h, |x| (slope(x) > 0.) == positive);
            check(l, split);
            check(split, h);
        } else {
            check(l, h)
        }
    }
    best.clamp(-1., 1.).acos()
}
fn bisect(mut lo: f64, mut hi: f64, left: impl Fn(f64) -> bool) -> f64 {
    for _ in 0..48 {
        let mid = (lo + hi) * 0.5;
        if left(mid) {
            lo = mid
        } else {
            hi = mid
        }
    }
    (lo + hi) * 0.5
}
