//! Stationary terminal hold only. Bound the goals of the actual solver, including
//! the alternative two-axis branch, before inspecting any transient state.
use super::{cross, dot, rotate, Array, JointState, Pair, Triple, RAD, V};

pub(super) type Cone = (Triple, f64);
pub(super) type Proof = Vec<(Vec<Pair>, f64)>;

#[derive(Clone, Copy, rustler::NifUnitEnum)]
pub(super) enum Reason {
    Exact,
    Singular,
    Ambiguous,
    Conditioning,
    Unresolved,
    Transient,
    Enclosed,
}

pub(super) struct Probe {
    inner: Vec<Vec<Pair>>,
    pub proof: Proof,
}

// An atan2 argument in a disk of radius e about a vector of length r
// changes direction by at most asin(e/r). Reject disks near the origin.
fn deviation(r: f64, e: f64) -> Result<f64, Reason> {
    if r <= e + 1e-9 {
        Err(Reason::Singular)
    } else {
        Ok((e / r).asin() / RAD + 1e-8)
    }
}

// None means no winding intersects travel. A partial intersection is
// ambiguous: a ray may select an edge instead of the unconstrained optimum.
fn winding(j: JointState, t: f64, w: f64) -> Result<Option<Pair>, Reason> {
    let first = ((j.lo - t - w) / 360.).ceil();
    let last = ((j.hi - t + w) / 360.).floor();
    if first > last {
        return Ok(None);
    }
    let x = t + first * 360.;
    if first != last || x - w <= j.lo || x + w >= j.hi {
        return Err(Reason::Ambiguous);
    }
    Ok(Some((x - w, x + w)))
}

fn goals(a: &Array, s: V, radius: f64) -> Result<Vec<Pair>, Reason> {
    let [j, k] = a.joints;
    let n = a.normal;
    // Each coordinate changes by at most the ray chord times the norm
    // of its basis vector. Pad for normalization and the mount tolerance.
    let e = 1.5 * radius + 1e-9;
    if a.count == 0 {
        return Ok(vec![]);
    }
    if !a.track {
        return Ok(a.joints[..a.count]
            .iter()
            .map(|j| {
                let x = j.value.unwrap_or_else(|| stop(j)).clamp(j.lo, j.hi);
                (x, x)
            })
            .collect());
    }
    let mut ranges = if a.count == 1 {
        let h = dot(n, j.axis);
        let x = dot(s, std::array::from_fn(|i| n[i] - j.axis[i] * h));
        let y = dot(s, cross(j.axis, n));
        let w = deviation(x.hypot(y), e)?;
        // If the cone can meet a gap, either stop can win the rewind
        // comparison. All windings and both stops fit in full travel.
        vec![winding(j, y.atan2(x) / RAD, w)
            .ok()
            .flatten()
            .unwrap_or((j.lo, j.hi))]
    } else {
        let u = cross(k.axis, j.axis);
        let (x, y, z) = (dot(s, u), dot(s, k.axis), dot(s, j.axis));
        let r = x.hypot(y);
        let az = y.atan2(x) / RAD;
        let el = z.atan2(r) / RAD;
        let bias = dot(n, j.axis).atan2(dot(n, u)) / RAD;
        let da = deviation(r, e)?;
        let de = deviation(r.hypot(z), 2. * radius + 1e-9)?;
        let mut unique = None;
        for (h, v) in [(az, bias - el), (az + 180., bias + el - 180.)] {
            let row = (winding(j, h, da), winding(k, v, de));
            match row {
                (Ok(None), _) | (_, Ok(None)) => (),
                (Ok(Some(p)), Ok(Some(q))) if unique.is_none() => unique = Some(vec![p, q]),
                _ => return Err(Reason::Ambiguous),
            }
        }
        unique.ok_or(Reason::Ambiguous)?
    };
    for ((l, h), j) in ranges.iter_mut().zip(a.joints) {
        let offset = j.value.unwrap_or(0.);
        *l = (*l + offset).clamp(j.lo, j.hi);
        *h = (*h + offset).clamp(j.lo, j.hi);
    }
    Ok(ranges)
}

fn stop(j: &JointState) -> f64 {
    j.x + j.v * j.v.abs() / (2. * j.accel)
}

fn contains(a: &Array, bounds: &[Pair]) -> bool {
    bounds.len() == a.count
        && bounds.iter().zip(&a.joints).all(|(&(l, h), j)| {
            let p = stop(j);
            l <= j.x && j.x <= h && l <= p && p <= h
        })
}

impl Probe {
    pub fn new(arrays: &[Array], (axis, radius): Cone, count: usize) -> Result<Self, Reason> {
        let s = axis.into();
        if !(0.0..0.5).contains(&radius) || (dot(s, s) - 1.).abs() > 1e-10 {
            return Err(Reason::Conditioning);
        }
        let mut inner = Vec::new();
        let mut proof = Vec::new();
        for a in arrays {
            let mut ranges = goals(a, s, radius)?;
            let mut outer = vec![];
            for ((l, h), j) in ranges.iter_mut().zip(a.joints) {
                // The position terms in execute are bounded by travel and
                // braking distance. Allow a generous per-step absolute error
                // for subtraction, sqrt, switching times and reconstructing p.
                let scale = 1. + j.lo.abs() + j.hi.abs() + j.speed * j.speed / j.accel;
                let pad = 1024. * f64::EPSILON * scale * (count + 1) as f64;
                if !(1e-6..=1e6).contains(&j.accel)
                    || !(1e-6..=1e6).contains(&j.speed)
                    || j.v.abs() > j.speed * (1. + 1e-9)
                    || pad > 0.01
                {
                    return Err(Reason::Conditioning);
                }
                *l -= 1e-8;
                *h += 1e-8;
                outer.push((*l - pad, *h + pad));
            }
            // Rotation about each axis moves a unit normal by at most
            // the angle change. Apply the spherical triangle inequality.
            let mut normal = a.normal;
            let mut angle = radius;
            for (&(l, h), j) in outer.iter().zip(a.joints).rev() {
                normal = rotate(j.axis, normal, (l + h) / 2.);
                angle += (h - l) * RAD / 2.;
            }
            // Subtract before acos as its derivative diverges at alignment.
            let center = (dot(normal, s) - 1e-9).clamp(-1., 1.).acos();
            let floor = ((center + angle).min(std::f64::consts::PI).cos() - 1e-9).max(0.);
            inner.push(ranges);
            proof.push((outer, floor));
        }
        Ok(Self { inner, proof })
    }

    // p moves monotonically toward the goal during acceleration and
    // coast, then stays fixed while braking. x stays in the hull of x0,
    // p0 and the goal, even on a reversal. Induct over retargets.
    pub fn entered(&self, arrays: &[Array]) -> bool {
        arrays.iter().zip(&self.inner).all(|(a, b)| contains(a, b))
    }
}

pub(super) fn verify(a: &Array, cosine: f64, (bounds, floor): &(Vec<Pair>, f64)) -> bool {
    contains(a, bounds) && cosine >= *floor
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::arrays::{solve, Totals};

    fn panel(count: usize) -> Array {
        let joint = JointState {
            axis: [0., 0., 1.],
            lo: -170.,
            hi: 170.,
            speed: 1.,
            accel: 0.2,
            ..Default::default()
        };
        Array {
            normal: [1., 0., 0.],
            area: 1.,
            count,
            track: true,
            joints: [
                joint,
                JointState {
                    axis: [0., 1., 0.],
                    lo: -80.,
                    hi: 80.,
                    ..joint
                },
            ],
            totals: Totals::default(),
        }
    }

    #[test]
    fn reversal_needs_both_position_and_braking_point() {
        let mut a = panel(1);
        a.joints[0].v = -1.;
        assert_eq!(stop(&a.joints[0]), -2.5);
        assert!(!contains(&a, &[(-1., 10.)]));
        let (mid, ..) = a.joints[0].execute(Some(10.), 10.);
        assert_eq!(mid, -2.5);
        assert!(contains(&a, &[(-2.5, 10.)]));
    }

    #[test]
    fn singular_cone_and_ambiguous_second_branch_decline() {
        for n in [1, 2] {
            assert!(matches!(
                Probe::new(&[panel(n)], ((0., 0., 1.), 0.01), 100),
                Err(Reason::Singular)
            ));
        }
        let mut a = panel(2);
        for j in &mut a.joints {
            j.lo = -200.;
            j.hi = 200.;
        }
        assert!(matches!(
            Probe::new(&[a], ((1., 0., 0.), 0.01), 100),
            Err(Reason::Ambiguous)
        ));
    }

    #[test]
    fn rewind_band_and_multiple_windings_need_full_travel() {
        let mut a = panel(1);
        a.joints[0].x = -150.;
        let ray = rotate(a.joints[0].axis, a.normal, 179.);
        assert_eq!(a.joints[0].hinge(a.normal, ray).0, 170.);
        assert_eq!(solve(a.normal, ray, a.joints, 1).0[0], -170.);
        for limit in [170., 540.] {
            a.joints[0].lo = -limit;
            a.joints[0].hi = limit;
            let p = Probe::new(&[a], (ray.into(), 0.02), 100).ok().unwrap();
            assert!(p.entered(&[a]));
            assert_eq!(p.proof[0].1, 0.);
            assert!(p.proof[0].0[0].0 <= -limit && p.proof[0].0[0].1 >= limit);
        }
    }

    #[test]
    fn seeded_retargets_preserve_endpoint_box_and_midpoint_floor() {
        // Exercise both signs of velocity, including reversals, on a
        // nonuniform mesh. Each midpoint can choose a new ray in the cone.
        let mut seed = 0x19a224b5_u64;
        let mut random = || {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            (seed >> 11) as f64 / (1_u64 << 53) as f64
        };
        for n in [1, 2] {
            for case in 0..256 {
                let mut a = panel(n);
                a.track = case % 4 < 2;
                for j in &mut a.joints[..n] {
                    j.x = (2. * random() - 1.) * (j.hi - 10.);
                    j.v = 2. * random() - 1.;
                    j.value = match case % 4 {
                        0 => Some(0.),
                        1 => Some(400. * random() - 200.),
                        2 => Some(2. * j.hi * random() - j.hi),
                        _ => None,
                    };
                }
                let axis = rotate(a.joints[0].axis, a.normal, 200. * random() - 100.);
                let axis = rotate(a.joints[1].axis, axis, 50. * random() - 25.);
                let p = Probe::new(&[a], (axis.into(), 0.01), 600).ok().unwrap();
                let mut entered = false;
                let mut checked = 0;
                for _ in 0..600 {
                    let ray = rotate([0., 1., 0.], axis, (random() - 0.5) * 0.01 / RAD);
                    let ray = rotate([0., 0., 1.], ray, (random() - 0.5) * 0.01 / RAD);
                    let cosine = a.step(None, ray, 0.01 + random() * 3., 1.);
                    if entered {
                        assert!(verify(&a, cosine, &p.proof[0]));
                        checked += 1;
                    }
                    entered |= p.entered(&[a]);
                }
                assert!(checked > 100);
            }
        }
    }
}
