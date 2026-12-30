use super::*;

pub(crate) fn norm(v: V) -> f64 {
    v.dot(v).sqrt()
}
pub(crate) fn unit(v: V) -> Result<V, Error> {
    let n = norm(v);
    if n.is_finite() && n >= 1e-12 {
        Ok(v.scale(1. / n))
    } else {
        Err(Error::InvalidDirection)
    }
}
pub(crate) fn normalized(q: Quaternion) -> Q {
    Q::checked(q.normalize_with(f64::sqrt).0).expect("product of finite unit rotations")
}
pub(crate) fn rotate(q: Q, v: V) -> V {
    normalized(q.quaternion()).rotate(v)
}
pub(crate) fn product(a: Q, b: Q) -> Q {
    normalized(a.quaternion().product(b.quaternion()))
}
// Keep libm calls separate on targets that contract sin and cos.
#[inline(never)]
pub(crate) fn sine(t: f64) -> f64 {
    t.sin()
}

// Keep trigonometry out of the inlined phase advance.
#[inline(never)]
pub(crate) fn increment(r: V) -> Q {
    let angle = norm(r);
    if angle == 0. {
        return Q::checked(Quaternion([1., 0., 0., 0.])).unwrap();
    }
    let half = angle * PI / 360.;
    let [x, y, z] = r.scale(1. / angle).scale(sine(half)).0;
    Q::checked(Quaternion([half.cos(), x, y, z])).unwrap()
}
pub(crate) fn delta(a: Q, b: Q) -> V {
    let a = normalized(a.quaternion());
    let b = normalized(b.quaternion());
    if a == b || a.quaternion().0.map(|x| -x) == b.quaternion().0 {
        return V::ZERO;
    }
    let mut q = normalized(product(b, a.conjugate()).quaternion())
        .quaternion()
        .0;
    if q[0] < 0. {
        q = q.map(|x| -x)
    }
    let [w, x, y, z] = q;
    let v = V([x, y, z]);
    let s = norm(v);
    if s == 0. {
        V::ZERO
    } else {
        v.scale(2. * s.atan2(w) * 180. / PI / s)
    }
}

/// Align payload +Z to the inertial look vector and +X to the projected
/// inertial roll reference. The mount actively maps body to payload.
pub fn attitude_for(look: V, roll: V, body_to_payload: Q) -> Result<Q, Error> {
    let z = unit(look)?;
    let r = unit(roll)?;
    let x = r - z.scale(z.dot(r));
    if norm(x) < 1e-8 {
        return Err(Error::RollReferenceSingular);
    }
    let x = unit(x)?;
    let y = z.cross(x);
    let [a, d, g] = x.0;
    let [b, e, h] = y.0;
    let [c, f, i] = z.0;
    let trace = a + e + i;
    let q = if trace > 0. {
        let s = 2. * (trace + 1.).sqrt();
        [s / 4., (h - f) / s, (c - g) / s, (d - b) / s]
    } else if a > e && a > i {
        let s = 2. * (1. + a - e - i).sqrt();
        [(h - f) / s, s / 4., (b + d) / s, (c + g) / s]
    } else if e > i {
        let s = 2. * (1. + e - a - i).sqrt();
        [(c - g) / s, (b + d) / s, s / 4., (f + h) / s]
    } else {
        let s = 2. * (1. + i - a - e).sqrt();
        [(d - b) / s, (c + g) / s, (f + h) / s, s / 4.]
    };
    Ok(product(normalized(Quaternion(q)), body_to_payload))
}
