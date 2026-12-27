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
pub fn limb(r: V, look: V, sun: V, radius: f64) -> (f64, f64) {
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
    let best = if m == 0. || h == 0. || l * dot(ray, side) >= cut * h {
        h
    } else {
        let cos = (cut / (l * m)).clamp(-1., 1.);
        let x = dot(ray, side) / m;
        x * cos + dot(cross(ray, side), radial).abs() / m * (1. - cos * cos).sqrt()
    };
    ((-l * z + k * best).clamp(-1., 1.).acos(), illumination)
}
