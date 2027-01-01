//! Conservative bounds for a stationary mount. The caller must establish
//! that the cone contains every remaining sampled Sun direction.
use super::{Axis, Drive, RAD, Travel, V, cross, dot, rotate};
type Pair = (f64, f64);
#[derive(Clone, Copy, Debug)]
pub struct Cone {
    axis: V,
    radius: f64,
}
impl Cone {
    /// Angular radius in radians.
    pub fn new(axis: V, radius: f64) -> Result<Self, Decline> {
        if !(0.0..0.5).contains(&radius) || !(0.0..=1e-10).contains(&(dot(axis, axis) - 1.).abs()) {
            return Err(Decline::Conditioning);
        }
        Ok(Self { axis, radius })
    }
}
#[derive(Clone, Debug, PartialEq)]
pub struct Proof {
    pub bounds: Vec<Travel>,
    pub cosine_floor: f64,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Decline {
    Singular,
    Ambiguous,
    Conditioning,
}

impl core::fmt::Display for Decline {
    fn fmt(&self, f: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        match self {
            Self::Singular => f.write_str("singular joint geometry"),
            Self::Ambiguous => f.write_str("ambiguous joint solution"),
            Self::Conditioning => f.write_str("ill-conditioned joint solution"),
        }
    }
}

impl core::error::Error for Decline {}

pub struct Probe {
    inner: Vec<Travel>,
    pub proof: Proof,
}
// An atan2 argument in a disk of radius e about a vector of length r
// changes direction by at most asin(e/r). Reject disks near the origin.
fn deviation(r: f64, e: f64) -> Result<f64, Decline> {
    if r <= e + 1e-9 {
        Err(Decline::Singular)
    } else {
        Ok((e / r).asin() / RAD + 1e-8)
    }
}

// None means no winding intersects travel. A partial intersection is
// ambiguous: a ray may select an edge instead of the unconstrained optimum.
fn winding(j: Axis, t: f64, w: f64) -> Result<Option<Pair>, Decline> {
    let first = ((j.joint.travel.min_deg - t - w) / 360.).ceil();
    let last = ((j.joint.travel.max_deg - t + w) / 360.).floor();
    if first > last {
        return Ok(None);
    }
    let x = t + first * 360.;
    if first != last || x - w <= j.joint.travel.min_deg || x + w >= j.joint.travel.max_deg {
        return Err(Decline::Ambiguous);
    }
    Ok(Some((x - w, x + w)))
}

fn goals(a: &Drive, s: V, radius: f64) -> Result<Vec<Pair>, Decline> {
    let [j, k] = a.joints;
    let n = a.normal;
    // Each coordinate changes by at most the ray chord times the norm
    // of its basis vector. Pad for normalization and the mount tolerance.
    let e = 1.5 * radius + 1e-9;
    if a.count == 0 {
        return Ok(vec![]);
    }
    if !a.tracks() {
        return Ok(a.joints[..a.count]
            .iter()
            .map(|j| {
                let x = j
                    .setting_deg
                    .unwrap_or_else(|| j.braking_point_deg())
                    .clamp(j.joint.travel.min_deg, j.joint.travel.max_deg);
                (x, x)
            })
            .collect());
    }
    let mut ranges = if a.count == 1 {
        let h = dot(n, j.joint.axis);
        let x = dot(s, std::array::from_fn(|i| n[i] - j.joint.axis[i] * h));
        let y = dot(s, cross(j.joint.axis, n));
        let w = deviation(x.hypot(y), e)?;
        // If the cone can meet a gap, either stop can win the rewind
        // comparison. All windings and both stops fit in full travel.
        vec![
            winding(j, y.atan2(x) / RAD, w)
                .ok()
                .flatten()
                .unwrap_or((j.joint.travel.min_deg, j.joint.travel.max_deg)),
        ]
    } else {
        let u = cross(k.joint.axis, j.joint.axis);
        let (x, y, z) = (dot(s, u), dot(s, k.joint.axis), dot(s, j.joint.axis));
        let r = x.hypot(y);
        let az = y.atan2(x) / RAD;
        let el = z.atan2(r) / RAD;
        let bias = dot(n, j.joint.axis).atan2(dot(n, u)) / RAD;
        let da = deviation(r, e)?;
        let de = deviation(r.hypot(z), 2. * radius + 1e-9)?;
        let mut unique = None;
        for (h, v) in [(az, bias - el), (az + 180., bias + el - 180.)] {
            let row = (winding(j, h, da), winding(k, v, de));
            match row {
                (Ok(None), _) | (_, Ok(None)) => (),
                (Ok(Some(p)), Ok(Some(q))) if unique.is_none() => unique = Some(vec![p, q]),
                _ => return Err(Decline::Ambiguous),
            }
        }
        unique.ok_or(Decline::Ambiguous)?
    };
    for ((l, h), j) in ranges.iter_mut().zip(&a.joints) {
        let offset = j.setting_deg.unwrap_or(0.);
        *l = (*l + offset).clamp(j.joint.travel.min_deg, j.joint.travel.max_deg);
        *h = (*h + offset).clamp(j.joint.travel.min_deg, j.joint.travel.max_deg);
    }
    Ok(ranges)
}

#[inline]
fn contains(a: &Drive, bounds: &[Travel]) -> bool {
    bounds.len() == a.count
        && bounds.iter().zip(&a.joints).all(
            |(
                &Travel {
                    min_deg: l,
                    max_deg: h,
                },
                j,
            )| {
                let p = j.braking_point_deg();
                l <= j.state.angle_deg && j.state.angle_deg <= h && l <= p && p <= h
            },
        )
}

impl Probe {
    /// Count all mesh epochs, including the initial endpoint.
    pub fn new(a: &Drive, cone: Cone, count: usize) -> Result<Self, Decline> {
        let Cone { axis: s, radius } = cone;
        let mut ranges = goals(a, s, radius)?;
        let mut outer = Vec::with_capacity(a.count);
        for ((l, h), j) in ranges.iter_mut().zip(&a.joints) {
            // The position terms in execute are bounded by travel and
            // braking distance. Allow a generous per-step absolute error
            // for subtraction, sqrt, switching times and reconstructing p.
            let scale = 1.
                + j.joint.travel.min_deg.abs()
                + j.joint.travel.max_deg.abs()
                + j.joint.max_rate_deg_s * j.joint.max_rate_deg_s / j.joint.max_accel_deg_s2;
            let pad = 1024. * f64::EPSILON * scale * (count as f64 + 1.);
            if !(1e-6..=1e6).contains(&j.joint.max_accel_deg_s2)
                || !(1e-6..=1e6).contains(&j.joint.max_rate_deg_s)
                || j.state.rate_deg_s.abs() > j.joint.max_rate_deg_s * (1. + 1e-9)
                || pad > 0.01
            {
                return Err(Decline::Conditioning);
            }
            *l -= 1e-8;
            *h += 1e-8;
            outer.push(Travel {
                min_deg: *l - pad,
                max_deg: *h + pad,
            });
        }
        // Rotation about each axis moves a unit normal by at most
        // the angle change. Apply the spherical triangle inequality.
        let mut normal = a.normal;
        let mut angle = radius;
        for (
            &Travel {
                min_deg: l,
                max_deg: h,
            },
            j,
        ) in outer.iter().zip(&a.joints).rev()
        {
            normal = rotate(j.joint.axis, normal, (l + h) / 2.);
            angle += (h - l) * RAD / 2.;
        }
        // Subtract before acos as its derivative diverges at alignment.
        let center = (dot(normal, s) - 1e-9).clamp(-1., 1.).acos();
        let floor = ((center + angle).min(std::f64::consts::PI).cos() - 1e-9).max(0.);

        let inner = ranges
            .into_iter()
            .map(|(min_deg, max_deg)| Travel { min_deg, max_deg })
            .collect();
        Ok(Self {
            inner,
            proof: Proof {
                bounds: outer,
                cosine_floor: floor,
            },
        })
    }
    // The braking point moves monotonically toward the goal, then stays
    // fixed during braking. Even on reversal the position remains in the
    // hull of its initial value, the braking point and the new goal.
    #[inline]
    pub fn entered(&self, drive: &Drive) -> bool {
        contains(drive, &self.inner)
    }
}
impl Proof {
    /// Check both endpoint positions and braking points, and midpoint incidence.
    #[inline]
    pub fn verify(&self, drive: &Drive, cosine: f64) -> bool {
        contains(drive, &self.bounds) && cosine >= self.cosine_floor
    }
}
#[cfg(test)]
mod tests {
    use super::*;

    use crate::{Joint, Mode, solve};
    fn panel(count: usize) -> Drive {
        let joint = Joint {
            axis: [0., 0., 1.],
            travel: Travel {
                min_deg: -170.,
                max_deg: 170.,
            },
            max_rate_deg_s: 1.,
            max_accel_deg_s2: 0.2,
        };
        let mut a = Drive::new(
            [1., 0., 0.],
            Mode::Track,
            &[Axis {
                joint,
                ..Default::default()
            }; 2],
        )
        .unwrap();
        a.joints[1].joint.axis = [0., 1., 0.];
        a.joints[1].joint.travel = Travel {
            min_deg: -80.,
            max_deg: 80.,
        };
        a.count = count;
        a
    }
    fn probe(a: Drive, axis: V, r: f64, n: usize) -> Result<Probe, Decline> {
        Probe::new(&a, Cone::new(axis, r)?, n)
    }
    #[test]
    fn reversal_needs_both_position_and_braking_point() {
        let mut a = panel(1);
        a.joints[0].state.rate_deg_s = -1.;
        assert_eq!(a.joints[0].braking_point_deg(), -2.5);
        assert!(!contains(
            &a,
            &[Travel {
                min_deg: -1.,
                max_deg: 10.
            }]
        ));
        let mid = a.joints[0].integrate(Some(10.), 10.).0;
        assert_eq!(mid, -2.5);
        assert!(contains(
            &a,
            &[Travel {
                min_deg: -2.5,
                max_deg: 10.
            }]
        ));
    }

    #[test]
    fn singular_cone_and_ambiguous_second_branch_decline() {
        for n in [1, 2] {
            assert!(matches!(
                probe(panel(n), [0., 0., 1.], 0.01, 100),
                Err(Decline::Singular)
            ));
        }
        let mut a = panel(2);
        for j in &mut a.joints {
            j.joint.travel.min_deg = -200.;
            j.joint.travel.max_deg = 200.;
        }
        assert!(matches!(
            probe(a, [1., 0., 0.], 0.01, 100),
            Err(Decline::Ambiguous)
        ));
    }

    #[test]
    fn rewind_band_and_multiple_windings_need_full_travel() {
        let mut a = panel(1);
        a.joints[0].state.angle_deg = -150.;
        let ray = rotate(a.joints[0].joint.axis, a.normal, 179.);
        assert_eq!(a.joints[0].hinge(a.normal, ray).0, 170.);
        assert_eq!(solve(a.normal, ray, a.joints, 1).0[0], -170.);
        for limit in [170., 540.] {
            a.joints[0].joint.travel.min_deg = -limit;
            a.joints[0].joint.travel.max_deg = limit;
            let p = probe(a, ray, 0.02, 100).ok().unwrap();
            assert!(p.entered(&a));
            assert_eq!(p.proof.cosine_floor, 0.);
            assert!(p.proof.bounds[0].min_deg <= -limit && p.proof.bounds[0].max_deg >= limit);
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
                a.mode = if case % 4 < 2 {
                    Mode::Track
                } else {
                    Mode::Commanded
                };
                for j in &mut a.joints[..n] {
                    j.state.angle_deg = (2. * random() - 1.) * (j.joint.travel.max_deg - 10.);
                    j.state.rate_deg_s = 2. * random() - 1.;
                    j.setting_deg = match case % 4 {
                        0 => Some(0.),
                        1 => Some(400. * random() - 200.),
                        2 => Some(2. * j.joint.travel.max_deg * random() - j.joint.travel.max_deg),
                        _ => None,
                    };
                }
                let axis = rotate(a.joints[0].joint.axis, a.normal, 200. * random() - 100.);
                let axis = rotate(a.joints[1].joint.axis, axis, 50. * random() - 25.);
                let p = probe(a, axis, 0.01, 600).ok().unwrap();
                let mut entered = false;
                let mut checked = 0;
                for _ in 0..600 {
                    let ray = rotate([0., 1., 0.], axis, (random() - 0.5) * 0.01 / RAD);
                    let ray = rotate([0., 0., 1.], ray, (random() - 0.5) * 0.01 / RAD);
                    let (next, step) = a.advance(None, ray, 0.01 + random() * 3.);
                    a = next;
                    if entered {
                        assert!(p.proof.verify(&a, step.cosine));
                        checked += 1;
                    }
                    entered |= p.entered(&a);
                }
                assert!(checked > 100);
            }
        }
    }
}
