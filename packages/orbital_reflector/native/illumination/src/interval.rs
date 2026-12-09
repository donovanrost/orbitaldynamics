// Shadow classifier for the Earth J2 reference sampler. Distances are km,
// time is seconds, angular speeds are radians/s except for the payload limit.
use super::{dot, norm, scale, sub, V};
use rustler::{Binary, Env, Error, NifResult, OwnedBinary};

const UNKNOWN: u8 = 2;
const EXCLUDED: u8 = 0;
const INTERIOR: u8 = 1;
const PAD: f64 = 1e-10;

fn fields<const N: usize>(bytes: &[u8]) -> NifResult<[f64; N]> {
    if bytes.len() != 8 * N {
        return Err(Error::BadArg);
    }
    let xs =
        std::array::from_fn(|i| f64::from_be_bytes(bytes[8 * i..8 * i + 8].try_into().unwrap()));
    if xs.iter().all(|x| x.is_finite()) {
        Ok(xs)
    } else {
        Err(Error::BadArg)
    }
}

struct Block {
    start: V,
    end: V,
    mid: V,
    error: f64,
    reach: f64,
    speed: f64,
    sun: V,
    angle: f64,
    duration: f64,
    omega: f64,
    sun_rate: f64,
    radius: f64,
    lookback: f64,
}

impl Block {
    fn new(b: [f64; 19]) -> Option<Self> {
        let [x, y, z, vx, vy, vz, ex, ey, ez, sx, sy, sz, angle, h, omega, sun_rate, acc, radius, lookback] =
            b;
        let p = [x, y, z];
        let v = [vx, vy, vz];
        let speed = norm(v);
        if h <= 0.
            || h > 60.
            || omega < 0.
            || sun_rate < 0.
            || acc <= 0.
            || radius <= 0.
            || lookback <= 0.
            || norm(p) - h * (speed + h * acc) <= radius + 1e-6
            || (norm([sx, sy, sz]) - 1.).abs() > 1e-12
        {
            return None;
        }
        let end = sub(p, scale(v, -h));
        let mid = sub(p, scale(v, -h / 2.));
        // A partial RK4 step stays within A*t²/2 of the straight line.
        // Include the independently integrated right-hand anchor.
        let error = (acc * h * h / 2.).max(norm(sub(end, [ex, ey, ez]))) + 1e-6;
        Some(Self {
            start: p,
            end,
            mid,
            error,
            reach: speed * h / 2. + error,
            speed,
            sun: [sx, sy, sz],
            angle,
            duration: h,
            omega,
            sun_rate,
            radius,
            lookback,
        })
    }

    fn classify(&self, s: [f64; 12]) -> [u8; 2] {
        let [ux, uy, uz, slope, min_el, max_sun, min_cos, dimension, target, required, power, max_rate] =
            s;
        let (sn, cs) = self.angle.sin_cos();
        let up = [cs * ux - sn * uy, sn * ux + cs * uy, uz];
        if (norm(up) - 1.).abs() > 1e-12
            || slope <= 0.
            || min_el < 0.
            || min_el > 1.
            || max_sun.abs() > 1.
            || !(0.0..=1.).contains(&min_cos)
            || dimension <= 0.
            || target < 0.
            || required <= 0.
            || power < 0.
            || max_rate <= 0.
        {
            return [UNKNOWN, 0];
        }
        let du = self.omega * self.duration / 2. + PAD;
        let ds = self.sun_rate * self.duration / 2. + PAD;
        let ray = sub(scale(up, self.radius), self.mid);
        let r = norm(ray);
        let dr = self.reach + self.radius * du;
        let lo = r - dr;
        let hi = r + dr;
        if lo <= 1e-6 {
            return [UNKNOWN, 0];
        }
        let d = scale(ray, 1. / r);
        // Keep the along-track line for the tangent-plane projection. Only
        // curvature and Earth rotation enter the uncertainty in that projection.
        let a = dot(self.start, up) - self.radius;
        let b = dot(self.end, up) - self.radius;
        let dp = self.error + (norm(self.mid) + self.reach) * du;
        let el_lo = ((a.min(b) - dp) / hi).max(0.);
        let el_hi = ((a.max(b) + dp) / lo).max(0.);
        let daylight = dot(up, self.sun);
        let axial = dot(self.mid, self.sun);
        let perp = norm(sub(self.mid, scale(self.sun, axial)));
        let shadow = axial.max(perp - self.radius);
        let shadow_pad = self.reach + norm(self.mid) * ds + 1e-6;
        let dot0 = dot(d, self.sun);
        let delta = dr / lo + ds + PAD;
        let cos_lo = ((1. + dot0 - delta).max(0.) / 2.).sqrt();
        let cos_hi = ((1. + dot0 + delta).min(2.).max(0.) / 2.).sqrt();
        let area = |dist: f64| std::f64::consts::PI * (slope * dist / 2.).powi(2);
        // Each tuple bounds a signed pass margin, with outward slack in its units.
        let margins = [
            (el_lo - min_el, el_hi - min_el, PAD),
            (
                max_sun - daylight - du - ds,
                max_sun - daylight + du + ds,
                PAD,
            ),
            (shadow - shadow_pad, shadow + shadow_pad, 1e-6),
            (cos_lo - min_cos, cos_hi - min_cos, PAD),
            (slope * lo - target, slope * hi - target, 1e-6),
            (
                0.05 * slope * lo - dimension,
                0.05 * slope * hi - dimension,
                1e-6,
            ),
            (
                power * cos_lo * el_lo / area(hi) - required,
                power * cos_hi * el_hi / area(lo) - required,
                PAD * (1. + required),
            ),
        ];
        let mut unresolved = 0;
        for (i, (low, high, pad)) in margins.into_iter().enumerate() {
            if high < -pad {
                return [EXCLUDED, (i + 1) as u8];
            }
            if !(low > pad) && unresolved == 0 {
                unresolved = (i + 1) as u8;
            }
        }
        if unresolved != 0 {
            return [UNKNOWN, unresolved];
        }
        // For t and t-L on this anchor the Taylor residual contributes twice.
        // For nonzero vectors, |unit(x)-unit(y)| <= |x-y|/min(|x|,|y|).
        // The bisector's unnormalized norm is 2*cos(incidence).
        let l = self.lookback;
        let motion = (self.speed + self.radius * self.omega) * l + 2. * self.error;
        let chord = (motion / lo + self.sun_rate * l + PAD) / (2. * cos_lo);
        let rate = 2. * (chord / 2.).min(1.).asin().to_degrees() / l;
        if l >= self.duration || !(rate + 1e-7 < max_rate) {
            [UNKNOWN, 8]
        } else {
            [INTERIOR, 0]
        } // only [start+lookback, end]
    }
}

// One fixed anchor interval and up to 4,096 distinct prepared site payloads.
#[rustler::nif(schedule = "DirtyCpu")]
fn classify_interval<'a>(
    env: Env<'a>,
    block: Binary<'a>,
    sites: Binary<'a>,
) -> NifResult<Binary<'a>> {
    let block = Block::new(fields(&block)?);
    if sites.len() % (12 * 8) != 0 || sites.len() / (12 * 8) > 4096 {
        return Err(Error::BadArg);
    }
    let mut out = OwnedBinary::new(2 * (sites.len() / (12 * 8))).ok_or(Error::BadArg)?;
    for (src, dst) in sites
        .chunks_exact(12 * 8)
        .zip(out.as_mut_slice().chunks_exact_mut(2))
    {
        let site = fields(src)?;
        dst.copy_from_slice(&block.as_ref().map_or([UNKNOWN, 0], |b| b.classify(site)));
    }
    Ok(Binary::from_owned(out, env))
}

#[cfg(test)]
mod tests {
    use super::*;

    // Overhead, stationary, sun perpendicular to the spacecraft radius.
    fn inputs() -> ([f64; 19], [f64; 12]) {
        (
            [
                7000., 0., 0., 0., 0., 0., 7000., 0., 0., 0., 1., 0., 0., 30., 0., 0., 0.01, 6378.,
                1.,
            ],
            [1., 0., 0., 10., 0.1, 0.2, 0.5, 1., 0., 1e-8, 1e5, 10.],
        )
    }

    #[test]
    fn requires_all_margins_and_a_known_tracking_history() {
        let (mut block, mut site) = inputs();
        assert_eq!(Block::new(block).unwrap().classify(site), [INTERIOR, 0]);
        site[5] = 0.;
        assert_eq!(Block::new(block).unwrap().classify(site), [UNKNOWN, 2]);
        site[5] = -0.1;
        assert_eq!(Block::new(block).unwrap().classify(site), [EXCLUDED, 2]);
        site[5] = 0.2;
        block[18] = 30.;
        assert_eq!(Block::new(block).unwrap().classify(site), [UNKNOWN, 8]);
    }

    #[test]
    fn a_displaced_right_anchor_enlarges_the_whole_interval_bound() {
        let (mut block, site) = inputs();
        block[6] = 6000.;
        assert_eq!(Block::new(block).unwrap().classify(site), [UNKNOWN, 0]);
        block[0] = 6378.;
        assert!(Block::new(block).is_none());
    }
}
